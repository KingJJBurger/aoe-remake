//! SQLite persistence layer for lightweight Argon2 user accounts, sessions, and match statistics.

use std::path::Path;
use std::str::FromStr;

use aoe_protocol::auth::{AuthSuccess, LeaderboardEntry, PlayerStats};
use aoe_protocol::sim_types::MatchSummary;
use argon2::password_hash::rand_core::OsRng;
use argon2::password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString};
use argon2::Argon2;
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
        if let Some(parent) = db_path.parent() {
            if !parent.as_os_str().is_empty() {
                let _ = tokio::fs::create_dir_all(parent).await;
            }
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
    pub async fn register_user(&self, username: &str, password: &str) -> Result<AuthSuccess, DbError> {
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
        })
    }

    /// Verifies username + Argon2id password and returns a fresh session token + profile.
    pub async fn login_user(&self, username: &str, password: &str) -> Result<AuthSuccess, DbError> {
        let row = sqlx::query("SELECT id, password_hash FROM users WHERE username = ?1")
            .bind(username.trim())
            .fetch_optional(&self.pool)
            .await?
            .ok_or(DbError::InvalidCredentials)?;

        let user_id: i64 = row.get("id");
        let stored_hash: String = row.get("password_hash");
        let password_owned = password.to_string();

        let verified = tokio::task::spawn_blocking(move || -> bool {
            PasswordHash::new(&stored_hash)
                .ok()
                .is_some_and(|parsed| {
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

    /// Resolves an existing session token back to its player profile.
    pub async fn resolve_session(&self, token: &str) -> Result<PlayerStats, DbError> {
        let row = sqlx::query("SELECT user_id FROM sessions WHERE token = ?1")
            .bind(token)
            .fetch_optional(&self.pool)
            .await?
            .ok_or(DbError::InvalidSession)?;

        let user_id: i64 = row.get("user_id");
        self.get_player_stats(user_id).await
    }

    /// Computes aggregated lifetime stats for `user_id`.
    pub async fn get_player_stats(&self, user_id: i64) -> Result<PlayerStats, DbError> {
        let user_row = sqlx::query("SELECT username FROM users WHERE id = ?1")
            .bind(user_id)
            .fetch_optional(&self.pool)
            .await?
            .ok_or(DbError::InvalidSession)?;
        let username: String = user_row.get("username");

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
            matches_played: stats_row.get::<i64, _>("matches_played") as u32,
            wins: stats_row.get::<i64, _>("wins") as u32,
            losses: stats_row.get::<i64, _>("losses") as u32,
            total_playtime_secs: stats_row.get::<i64, _>("total_playtime_secs") as u64,
            total_resources_gathered: stats_row.get::<i64, _>("total_resources_gathered") as u64,
            total_units_killed: stats_row.get::<i64, _>("total_units_killed") as u64,
            total_units_lost: stats_row.get::<i64, _>("total_units_lost") as u64,
            total_score: stats_row.get::<i64, _>("total_score") as u64,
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

        sqlx::query(
            r"
            INSERT OR REPLACE INTO matches (id, map_size, started_at, ended_at, duration_secs, winner_team)
            VALUES (?1, ?2, ?3, ?4, ?5, ?6)
            ",
        )
        .bind(&summary.match_id)
        .bind(summary.map_size.label())
        .bind(started_at)
        .bind(&ended_at)
        .bind(summary.duration_secs as i64)
        .bind(summary.winner_team.map(i64::from))
        .execute(&mut *tx)
        .await?;

        for p in &summary.players {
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
        Ok(())
    }

    /// Lightweight DB health check.
    pub async fn ping(&self) -> bool {
        sqlx::query("SELECT 1").execute(&self.pool).await.is_ok()
    }
}
