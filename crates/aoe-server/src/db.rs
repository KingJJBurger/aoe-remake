//! SQLite persistence layer for lightweight Argon2 user accounts, sessions, and match statistics.

use std::path::Path;
use std::str::FromStr;

use aoe_protocol::auth::{
    AuthSuccess, LeaderboardEntry, MatchHistoryEntry, OfflineStatsMigration, PlayerStats,
};
use aoe_protocol::sim_types::MatchSummary;
use argon2::Argon2;
use argon2::password_hash::rand_core::OsRng;
use argon2::password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString};
use chrono::Utc;
use sqlx::sqlite::{SqliteConnectOptions, SqliteJournalMode, SqlitePoolOptions};
use sqlx::{Row, SqlitePool};
use thiserror::Error;
use uuid::Uuid;

#[derive(Debug, Error)]
pub enum DbError {
    #[error("database error: {0}")]
    Sqlx(#[from] sqlx::Error),
    #[error("invalid username (3..=24 ASCII alphanumeric/underscore chars)")]
    InvalidUsername,
    #[error("password must be at least 6 characters")]
    WeakPassword,
    #[error("username is already taken")]
    UsernameTaken,
    #[error("invalid username or password")]
    InvalidCredentials,
    #[error("invalid or expired session token")]
    InvalidSession,
    #[error("account is banned: {0}")]
    Banned(String),
    #[error("user not found")]
    UserNotFound,
    #[error("password hashing failed: {0}")]
    HashError(String),
}

/// Async SQLite repository for users, sessions, matches, and leaderboard stats.
#[derive(Clone)]
pub struct Database {
    pool: SqlitePool,
}

impl Database {
    /// Opens (or creates) the SQLite database at `db_path` and runs schema initialization.
    pub async fn connect(db_path: &Path) -> Result<Self, DbError> {
        if let Some(parent) = db_path.parent()
            && !parent.as_os_str().is_empty()
        {
            let _ = tokio::fs::create_dir_all(parent).await;
        }

        let url = format!("sqlite://{}", db_path.display());
        let opts = SqliteConnectOptions::from_str(&url)?
            .create_if_missing(true)
            .journal_mode(SqliteJournalMode::Wal)
            .foreign_keys(true);

        let pool = SqlitePoolOptions::new()
            .max_connections(8)
            .connect_with(opts)
            .await?;

        let db = Self { pool };
        db.init_schema().await?;
        Ok(db)
    }

    async fn init_schema(&self) -> Result<(), DbError> {
        sqlx::query(
            r"
            CREATE TABLE IF NOT EXISTS users (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                username TEXT NOT NULL UNIQUE COLLATE NOCASE,
                password_hash TEXT NOT NULL,
                created_at TEXT NOT NULL
            );
            ",
        )
        .execute(&self.pool)
        .await?;

        sqlx::query(
            r"
            CREATE TABLE IF NOT EXISTS sessions (
                token TEXT PRIMARY KEY,
                user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                created_at TEXT NOT NULL
            );
            ",
        )
        .execute(&self.pool)
        .await?;

        sqlx::query(
            r"
            CREATE TABLE IF NOT EXISTS matches (
                id TEXT PRIMARY KEY,
                map_size TEXT NOT NULL,
                started_at TEXT NOT NULL,
                ended_at TEXT NOT NULL,
                duration_secs INTEGER NOT NULL,
                winner_team INTEGER
            );
            ",
        )
        .execute(&self.pool)
        .await?;

        sqlx::query(
            r"
            CREATE TABLE IF NOT EXISTS match_players (
                match_id TEXT NOT NULL REFERENCES matches(id) ON DELETE CASCADE,
                user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                civ_id INTEGER NOT NULL,
                team INTEGER NOT NULL,
                result TEXT NOT NULL,
                units_killed INTEGER NOT NULL,
                units_lost INTEGER NOT NULL,
                resources_gathered INTEGER NOT NULL,
                score INTEGER NOT NULL,
                PRIMARY KEY (match_id, user_id)
            );
            ",
        )
        .execute(&self.pool)
        .await?;

        sqlx::query(
            r"
            CREATE TABLE IF NOT EXISTS offline_migrations (
                migration_id TEXT PRIMARY KEY,
                user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                migrated_at TEXT NOT NULL
            );
            ",
        )
        .execute(&self.pool)
        .await?;

        // Safe additive migrations for existing SQLite databases (preserves all existing accounts!)
        for stmt in [
            "ALTER TABLE users ADD COLUMN banned INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE users ADD COLUMN ban_reason TEXT NOT NULL DEFAULT ''",
            "ALTER TABLE users ADD COLUMN must_change_password INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE users ADD COLUMN extra_playtime_secs INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE users ADD COLUMN extra_matches INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE users ADD COLUMN extra_wins INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE users ADD COLUMN extra_resources INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE users ADD COLUMN extra_kills INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE matches ADD COLUMN map_type TEXT NOT NULL DEFAULT 'Inland'",
            "ALTER TABLE matches ADD COLUMN summary_json TEXT NOT NULL DEFAULT ''",
        ] {
            let _ = sqlx::query(stmt).execute(&self.pool).await;
        }

        Ok(())
    }

    fn validate_username(username: &str) -> Result<String, DbError> {
        let trimmed = username.trim();
        let valid = (3..=24).contains(&trimmed.len())
            && trimmed
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-');
        if !valid {
            return Err(DbError::InvalidUsername);
        }
        Ok(trimmed.to_string())
    }

    /// Registers a new user with an Argon2id password hash and returns an active session.
    pub async fn register_user(
        &self,
        username: &str,
        password: &str,
    ) -> Result<AuthSuccess, DbError> {
        let clean_name = Self::validate_username(username)?;
        if password.len() < 6 {
            return Err(DbError::WeakPassword);
        }

        let password_owned = password.to_string();
        let hash = tokio::task::spawn_blocking(move || -> Result<String, DbError> {
            let salt = SaltString::generate(&mut OsRng);
            Argon2::default()
                .hash_password(password_owned.as_bytes(), &salt)
                .map(|h| h.to_string())
                .map_err(|e| DbError::HashError(e.to_string()))
        })
        .await
        .map_err(|e| DbError::HashError(e.to_string()))??;

        let now = Utc::now().to_rfc3339();
        let insert_res = sqlx::query(
            "INSERT INTO users (username, password_hash, created_at) VALUES (?1, ?2, ?3)",
        )
        .bind(&clean_name)
        .bind(&hash)
        .bind(&now)
        .execute(&self.pool)
        .await;

        let user_id = match insert_res {
            Ok(res) => res.last_insert_rowid(),
            Err(sqlx::Error::Database(db_err)) if db_err.is_unique_violation() => {
                return Err(DbError::UsernameTaken);
            }
            Err(e) => return Err(DbError::Sqlx(e)),
        };

        let token = self.create_session(user_id).await?;
        let profile = self.get_player_stats(user_id).await?;
        Ok(AuthSuccess {
            session_token: token,
            profile,
            must_change_password: false,
        })
    }

    /// Verifies username + Argon2id password and returns a fresh session token + profile.
    pub async fn login_user(&self, username: &str, password: &str) -> Result<AuthSuccess, DbError> {
        let row = sqlx::query(
            "SELECT id, password_hash, banned, ban_reason, must_change_password FROM users WHERE username = ?1",
        )
        .bind(username.trim())
        .fetch_optional(&self.pool)
        .await?
        .ok_or(DbError::InvalidCredentials)?;

        let user_id: i64 = row.get("id");
        let stored_hash: String = row.get("password_hash");
        let banned: i64 = row.get("banned");
        let ban_reason: String = row.get("ban_reason");
        let must_change_password: i64 = row.get("must_change_password");
        if banned != 0 {
            let reason = if ban_reason.is_empty() {
                "Kein Grund angegeben".to_string()
            } else {
                ban_reason
            };
            return Err(DbError::Banned(reason));
        }
        let password_owned = password.to_string();

        let verified = tokio::task::spawn_blocking(move || -> bool {
            PasswordHash::new(&stored_hash).is_ok_and(|parsed| {
                Argon2::default()
                    .verify_password(password_owned.as_bytes(), &parsed)
                    .is_ok()
            })
        })
        .await
        .unwrap_or(false);

        if !verified {
            return Err(DbError::InvalidCredentials);
        }

        let token = self.create_session(user_id).await?;
        let profile = self.get_player_stats(user_id).await?;
        Ok(AuthSuccess {
            session_token: token,
            profile,
            must_change_password: must_change_password != 0,
        })
    }

    async fn create_session(&self, user_id: i64) -> Result<String, DbError> {
        let token = Uuid::new_v4().to_string();
        let now = Utc::now().to_rfc3339();
        sqlx::query("INSERT INTO sessions (token, user_id, created_at) VALUES (?1, ?2, ?3)")
            .bind(&token)
            .bind(user_id)
            .bind(&now)
            .execute(&self.pool)
            .await?;
        Ok(token)
    }

    /// Resolves an existing session token back to its player profile (enforcing ban checks).
    pub async fn resolve_session(&self, token: &str) -> Result<(PlayerStats, bool), DbError> {
        let row = sqlx::query(
            r"
            SELECT s.user_id, u.banned, u.ban_reason, u.must_change_password
            FROM sessions s
            JOIN users u ON u.id = s.user_id
            WHERE s.token = ?1
            ",
        )
        .bind(token)
        .fetch_optional(&self.pool)
        .await?
        .ok_or(DbError::InvalidSession)?;

        let user_id: i64 = row.get("user_id");
        let banned: i64 = row.get("banned");
        let ban_reason: String = row.get("ban_reason");
        let must_change: i64 = row.get("must_change_password");
        if banned != 0 {
            return Err(DbError::Banned(if ban_reason.is_empty() {
                "Kein Grund angegeben".to_string()
            } else {
                ban_reason
            }));
        }
        let stats = self.get_player_stats(user_id).await?;
        Ok((stats, must_change != 0))
    }

    /// Computes aggregated lifetime stats for `user_id` (including migrated offline stats & playtime).
    pub async fn get_player_stats(&self, user_id: i64) -> Result<PlayerStats, DbError> {
        let user_row = sqlx::query(
            "SELECT username, extra_playtime_secs, extra_matches, extra_wins, extra_resources, extra_kills FROM users WHERE id = ?1",
        )
        .bind(user_id)
        .fetch_optional(&self.pool)
        .await?
        .ok_or(DbError::InvalidSession)?;
        let username: String = user_row.get("username");
        let extra_playtime: i64 = user_row.get("extra_playtime_secs");
        let extra_matches: i64 = user_row.get("extra_matches");
        let extra_wins: i64 = user_row.get("extra_wins");
        let extra_resources: i64 = user_row.get("extra_resources");
        let extra_kills: i64 = user_row.get("extra_kills");

        let stats_row = sqlx::query(
            r"
            SELECT
                COUNT(mp.match_id) AS matches_played,
                COALESCE(SUM(CASE WHEN mp.result = 'win' THEN 1 ELSE 0 END), 0) AS wins,
                COALESCE(SUM(CASE WHEN mp.result = 'loss' THEN 1 ELSE 0 END), 0) AS losses,
                COALESCE(SUM(m.duration_secs), 0) AS total_playtime_secs,
                COALESCE(SUM(mp.resources_gathered), 0) AS total_resources_gathered,
                COALESCE(SUM(mp.units_killed), 0) AS total_units_killed,
                COALESCE(SUM(mp.units_lost), 0) AS total_units_lost,
                COALESCE(SUM(mp.score), 0) AS total_score
            FROM match_players mp
            JOIN matches m ON m.id = mp.match_id
            WHERE mp.user_id = ?1
            ",
        )
        .bind(user_id)
        .fetch_one(&self.pool)
        .await?;

        Ok(PlayerStats {
            user_id,
            username,
            matches_played: (stats_row.get::<i64, _>("matches_played") + extra_matches).max(0)
                as u32,
            wins: (stats_row.get::<i64, _>("wins") + extra_wins).max(0) as u32,
            losses: stats_row.get::<i64, _>("losses").max(0) as u32,
            total_playtime_secs: (stats_row.get::<i64, _>("total_playtime_secs") + extra_playtime)
                .max(0) as u64,
            total_resources_gathered: (stats_row.get::<i64, _>("total_resources_gathered")
                + extra_resources)
                .max(0) as u64,
            total_units_killed: (stats_row.get::<i64, _>("total_units_killed") + extra_kills).max(0)
                as u64,
            total_units_lost: stats_row.get::<i64, _>("total_units_lost").max(0) as u64,
            total_score: stats_row.get::<i64, _>("total_score").max(0) as u64,
        })
    }

    /// Returns top players ranked by wins and cumulative score.
    pub async fn get_leaderboard(&self, limit: u32) -> Result<Vec<LeaderboardEntry>, DbError> {
        let capped = i64::from(limit.clamp(1, 100));
        let rows = sqlx::query(
            r"
            SELECT
                u.username AS username,
                COALESCE(SUM(CASE WHEN mp.result = 'win' THEN 1 ELSE 0 END), 0) AS wins,
                COALESCE(SUM(CASE WHEN mp.result = 'loss' THEN 1 ELSE 0 END), 0) AS losses,
                COALESCE(SUM(mp.score), 0) AS total_score,
                COALESCE(SUM(mp.units_killed), 0) AS total_units_killed
            FROM users u
            LEFT JOIN match_players mp ON mp.user_id = u.id
            GROUP BY u.id
            ORDER BY wins DESC, total_score DESC, u.username ASC
            LIMIT ?1
            ",
        )
        .bind(capped)
        .fetch_all(&self.pool)
        .await?;

        Ok(rows
            .into_iter()
            .enumerate()
            .map(|(i, row)| LeaderboardEntry {
                rank: (i + 1) as u32,
                username: row.get("username"),
                wins: row.get::<i64, _>("wins") as u32,
                losses: row.get::<i64, _>("losses") as u32,
                total_score: row.get::<i64, _>("total_score") as u64,
                total_units_killed: row.get::<i64, _>("total_units_killed") as u64,
            })
            .collect())
    }

    /// Persists a completed match and per-player statistics transactionally.
    pub async fn save_match_summary(
        &self,
        started_at: &str,
        summary: &MatchSummary,
    ) -> Result<(), DbError> {
        let mut tx = self.pool.begin().await?;
        let ended_at = Utc::now().to_rfc3339();
        let summary_json = serde_json::to_string(summary).unwrap_or_default();

        sqlx::query(
            r"
            INSERT OR REPLACE INTO matches (id, map_size, map_type, started_at, ended_at, duration_secs, winner_team, summary_json)
            VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
            ",
        )
        .bind(&summary.match_id)
        .bind(summary.map_size.label())
        .bind(summary.map_type.label())
        .bind(started_at)
        .bind(&ended_at)
        .bind(summary.duration_secs as i64)
        .bind(summary.winner_team.map(i64::from))
        .bind(&summary_json)
        .execute(&mut *tx)
        .await?;

        for p in &summary.players {
            // Skip synthetic negative user IDs used by AI bot slots so FK constraint stays happy
            if p.user_id <= 0 {
                continue;
            }
            let result = if p.won { "win" } else { "loss" };
            sqlx::query(
                r"
                INSERT OR REPLACE INTO match_players
                    (match_id, user_id, civ_id, team, result, units_killed, units_lost, resources_gathered, score)
                VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)
                ",
            )
            .bind(&summary.match_id)
            .bind(p.user_id)
            .bind(i64::from(p.civ as u8))
            .bind(i64::from(p.team))
            .bind(result)
            .bind(i64::from(p.units_killed))
            .bind(i64::from(p.units_lost))
            .bind(p.resources_gathered as i64)
            .bind(p.score as i64)
            .execute(&mut *tx)
            .await?;
        }

        tx.commit().await?;
        sqlx::query(
            r"
            CREATE TABLE IF NOT EXISTS offline_migrations (
                migration_id TEXT PRIMARY KEY,
                user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                migrated_at TEXT NOT NULL
            );
            ",
        )
        .execute(&self.pool)
        .await?;

        // Safe additive migrations for existing SQLite databases (preserves all existing accounts!)
        for stmt in [
            "ALTER TABLE users ADD COLUMN banned INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE users ADD COLUMN ban_reason TEXT NOT NULL DEFAULT ''",
            "ALTER TABLE users ADD COLUMN must_change_password INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE users ADD COLUMN extra_playtime_secs INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE users ADD COLUMN extra_matches INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE users ADD COLUMN extra_wins INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE users ADD COLUMN extra_resources INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE users ADD COLUMN extra_kills INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE matches ADD COLUMN map_type TEXT NOT NULL DEFAULT 'Inland'",
            "ALTER TABLE matches ADD COLUMN summary_json TEXT NOT NULL DEFAULT ''",
        ] {
            let _ = sqlx::query(stmt).execute(&self.pool).await;
        }

        Ok(())
    }

    /// Lightweight DB health check.
    pub async fn ping(&self) -> bool {
        sqlx::query("SELECT 1").execute(&self.pool).await.is_ok()
    }

    /// Changes a player's password after verifying the current password (clears `must_change_password`).
    pub async fn change_password(
        &self,
        user_id: i64,
        current_password: &str,
        new_password: &str,
    ) -> Result<(), DbError> {
        if new_password.len() < 6 {
            return Err(DbError::WeakPassword);
        }
        let row = sqlx::query("SELECT password_hash FROM users WHERE id = ?1")
            .bind(user_id)
            .fetch_optional(&self.pool)
            .await?
            .ok_or(DbError::UserNotFound)?;
        let stored_hash: String = row.get("password_hash");
        let cur_owned = current_password.to_string();
        let ok = tokio::task::spawn_blocking(move || -> bool {
            PasswordHash::new(&stored_hash).is_ok_and(|parsed| {
                Argon2::default()
                    .verify_password(cur_owned.as_bytes(), &parsed)
                    .is_ok()
            })
        })
        .await
        .unwrap_or(false);
        if !ok {
            return Err(DbError::InvalidCredentials);
        }
        let new_owned = new_password.to_string();
        let new_hash = tokio::task::spawn_blocking(move || -> Result<String, DbError> {
            let salt = SaltString::generate(&mut OsRng);
            Argon2::default()
                .hash_password(new_owned.as_bytes(), &salt)
                .map(|h| h.to_string())
                .map_err(|e| DbError::HashError(e.to_string()))
        })
        .await
        .map_err(|e| DbError::HashError(e.to_string()))??;
        sqlx::query("UPDATE users SET password_hash = ?1, must_change_password = 0 WHERE id = ?2")
            .bind(&new_hash)
            .bind(user_id)
            .execute(&self.pool)
            .await?;
        Ok(())
    }

    /// Idempotent migration of offline singleplayer playtime & stats into an online account.
    pub async fn sync_offline_stats(
        &self,
        user_id: i64,
        mig: &OfflineStatsMigration,
    ) -> Result<PlayerStats, DbError> {
        let mut tx = self.pool.begin().await?;
        let exists = sqlx::query("SELECT 1 FROM offline_migrations WHERE migration_id = ?1")
            .bind(&mig.migration_id)
            .fetch_optional(&mut *tx)
            .await?;
        if exists.is_none() && !mig.migration_id.trim().is_empty() {
            let now = Utc::now().to_rfc3339();
            sqlx::query(
                "INSERT INTO offline_migrations (migration_id, user_id, migrated_at) VALUES (?1, ?2, ?3)",
            )
            .bind(&mig.migration_id)
            .bind(user_id)
            .bind(&now)
            .execute(&mut *tx)
            .await?;
            sqlx::query(
                r"
                UPDATE users SET
                    extra_playtime_secs = extra_playtime_secs + ?1,
                    extra_matches = extra_matches + ?2,
                    extra_wins = extra_wins + ?3,
                    extra_resources = extra_resources + ?4,
                    extra_kills = extra_kills + ?5
                WHERE id = ?6
                ",
            )
            .bind(mig.offline_playtime_secs.min(100_000_000) as i64)
            .bind(i64::from(mig.offline_matches.min(100_000)))
            .bind(i64::from(mig.offline_wins.min(100_000)))
            .bind(mig.offline_resources.min(100_000_000) as i64)
            .bind(mig.offline_kills.min(10_000_000) as i64)
            .bind(user_id)
            .execute(&mut *tx)
            .await?;
        }
        tx.commit().await?;
        self.get_player_stats(user_id).await
    }

    /// Accumulates online client playtime seconds (clamped per heartbeat for safety).
    pub async fn add_playtime(&self, user_id: i64, delta_secs: u64) -> Result<(), DbError> {
        let clamped = delta_secs.min(600) as i64;
        sqlx::query(
            "UPDATE users SET extra_playtime_secs = extra_playtime_secs + ?1 WHERE id = ?2",
        )
        .bind(clamped)
        .bind(user_id)
        .execute(&self.pool)
        .await?;
        Ok(())
    }

    /// Returns recent match history entries (with embedded `summary_json` curves!).
    pub async fn get_match_history(
        &self,
        user_id_filter: Option<i64>,
        limit: u32,
    ) -> Result<Vec<MatchHistoryEntry>, DbError> {
        let capped = i64::from(limit.clamp(1, 50));
        let rows = if let Some(uid) = user_id_filter {
            sqlx::query(
                r"
                SELECT m.id, m.started_at, m.duration_secs, m.map_size, m.map_type, m.winner_team, m.summary_json
                FROM matches m
                JOIN match_players mp ON mp.match_id = m.id
                WHERE mp.user_id = ?1
                ORDER BY m.started_at DESC
                LIMIT ?2
                ",
            )
            .bind(uid)
            .bind(capped)
            .fetch_all(&self.pool)
            .await?
        } else {
            sqlx::query(
                r"
                SELECT id, started_at, duration_secs, map_size, map_type, winner_team, summary_json
                FROM matches
                ORDER BY started_at DESC
                LIMIT ?1
                ",
            )
            .bind(capped)
            .fetch_all(&self.pool)
            .await?
        };
        Ok(rows
            .into_iter()
            .map(|r| MatchHistoryEntry {
                match_id: r.get("id"),
                started_at: r.get("started_at"),
                duration_secs: r.get::<i64, _>("duration_secs").max(0) as u64,
                map_size: r.get("map_size"),
                map_type: r.get("map_type"),
                winner_team: r.get::<Option<i64>, _>("winner_team").map(|v| v as u8),
                summary_json: r.get("summary_json"),
            })
            .collect())
    }

    /// Lists all registered users for the `/admin` web panel.
    pub async fn admin_list_users(&self) -> Result<Vec<serde_json::Value>, DbError> {
        let rows = sqlx::query(
            r"
            SELECT u.id, u.username, u.created_at, u.banned, u.ban_reason, u.must_change_password,
                   u.extra_playtime_secs, u.extra_matches, u.extra_wins,
                   COUNT(mp.match_id) AS online_matches,
                   COALESCE(SUM(CASE WHEN mp.result = 'win' THEN 1 ELSE 0 END), 0) AS online_wins,
                   COALESCE(SUM(m.duration_secs), 0) AS online_playtime_secs
            FROM users u
            LEFT JOIN match_players mp ON mp.user_id = u.id
            LEFT JOIN matches m ON m.id = mp.match_id
            GROUP BY u.id
            ORDER BY u.id ASC
            ",
        )
        .fetch_all(&self.pool)
        .await?;
        Ok(rows
            .into_iter()
            .map(|r| {
                let extra_pt: i64 = r.get("extra_playtime_secs");
                let on_pt: i64 = r.get("online_playtime_secs");
                let extra_m: i64 = r.get("extra_matches");
                let on_m: i64 = r.get("online_matches");
                let extra_w: i64 = r.get("extra_wins");
                let on_w: i64 = r.get("online_wins");
                serde_json::json!({
                    "id": r.get::<i64, _>("id"),
                    "username": r.get::<String, _>("username"),
                    "created_at": r.get::<String, _>("created_at"),
                    "banned": r.get::<i64, _>("banned") != 0,
                    "ban_reason": r.get::<String, _>("ban_reason"),
                    "must_change_password": r.get::<i64, _>("must_change_password") != 0,
                    "matches_played": on_m + extra_m,
                    "wins": on_w + extra_w,
                    "total_playtime_secs": on_pt + extra_pt,
                })
            })
            .collect())
    }

    pub async fn admin_set_ban(
        &self,
        user_id: i64,
        banned: bool,
        reason: &str,
    ) -> Result<(), DbError> {
        let res = sqlx::query("UPDATE users SET banned = ?1, ban_reason = ?2 WHERE id = ?3")
            .bind(i64::from(banned))
            .bind(reason.trim())
            .bind(user_id)
            .execute(&self.pool)
            .await?;
        if res.rows_affected() == 0 {
            return Err(DbError::UserNotFound);
        }
        if banned {
            sqlx::query("DELETE FROM sessions WHERE user_id = ?1")
                .bind(user_id)
                .execute(&self.pool)
                .await?;
        }
        Ok(())
    }

    pub async fn admin_reset_password(
        &self,
        user_id: i64,
        temp_password: &str,
    ) -> Result<(), DbError> {
        if temp_password.len() < 6 {
            return Err(DbError::WeakPassword);
        }
        let pw = temp_password.to_string();
        let hash = tokio::task::spawn_blocking(move || -> Result<String, DbError> {
            let salt = SaltString::generate(&mut OsRng);
            Argon2::default()
                .hash_password(pw.as_bytes(), &salt)
                .map(|h| h.to_string())
                .map_err(|e| DbError::HashError(e.to_string()))
        })
        .await
        .map_err(|e| DbError::HashError(e.to_string()))??;
        let res = sqlx::query(
            "UPDATE users SET password_hash = ?1, must_change_password = 1 WHERE id = ?2",
        )
        .bind(&hash)
        .bind(user_id)
        .execute(&self.pool)
        .await?;
        if res.rows_affected() == 0 {
            return Err(DbError::UserNotFound);
        }
        sqlx::query("DELETE FROM sessions WHERE user_id = ?1")
            .bind(user_id)
            .execute(&self.pool)
            .await?;
        Ok(())
    }

    pub async fn admin_delete_user(&self, user_id: i64) -> Result<(), DbError> {
        let res = sqlx::query("DELETE FROM users WHERE id = ?1")
            .bind(user_id)
            .execute(&self.pool)
            .await?;
        if res.rows_affected() == 0 {
            return Err(DbError::UserNotFound);
        }
        Ok(())
    }
}
