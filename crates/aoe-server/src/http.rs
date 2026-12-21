//! Axum HTTP + WebSocket router for `aoe-server` including the built-in `/admin` web panel.

use axum::extract::{Path, Query, State, WebSocketUpgrade};
use axum::http::{HeaderMap, StatusCode};
use axum::response::{Html, IntoResponse};
use axum::routing::{delete, get, post};
use axum::{Json, Router};
use serde::{Deserialize, Serialize};
use tower_http::cors::CorsLayer;
use tower_http::trace::TraceLayer;

use crate::state::AppState;
use crate::ws::handle_socket;

#[derive(Serialize)]
struct HealthResponse {
    status: &'static str,
    service: &'static str,
    version: &'static str,
    protocol_version: u32,
}

#[derive(Deserialize)]
struct LeaderboardQuery {
    limit: Option<u32>,
}

#[derive(Deserialize)]
struct BanBody {
    banned: bool,
    #[serde(default)]
    reason: String,
}

#[derive(Deserialize)]
struct KickBody {
    #[serde(default = "default_kick_reason")]
    reason: String,
}

fn default_kick_reason() -> String {
    "Vom Administrator entfernt.".to_string()
}

#[derive(Deserialize)]
struct ResetPasswordBody {
    new_password: String,
}

#[derive(Deserialize)]
struct NoticeBody {
    message: String,
}

/// Builds the full HTTP + WebSocket Axum router.
pub fn build_router(state: AppState) -> Router {
    Router::new()
        .route("/health", get(health_handler))
        .route("/admin", get(admin_page_handler))
        .route("/api/v1/status", get(status_handler))
        .route("/api/v1/leaderboard", get(leaderboard_handler))
        .route("/api/v1/lobbies", get(lobbies_handler))
        .route("/api/v1/matches", get(matches_handler))
        .route("/api/v1/admin/overview", get(admin_overview_handler))
        .route("/api/v1/admin/users", get(admin_users_handler))
        .route(
            "/api/v1/admin/users/{id}",
            delete(admin_delete_user_handler),
        )
        .route("/api/v1/admin/users/{id}/ban", post(admin_ban_user_handler))
        .route(
            "/api/v1/admin/users/{id}/kick",
            post(admin_kick_user_handler),
        )
        .route(
            "/api/v1/admin/users/{id}/reset-password",
            post(admin_reset_password_handler),
        )
        .route(
            "/api/v1/admin/lobbies/{id}",
            delete(admin_close_lobby_handler),
        )
        .route("/api/v1/admin/matches", get(matches_handler))
        .route("/api/v1/admin/notice", post(admin_notice_handler))
        .route("/ws", get(ws_upgrade_handler))
        .layer(CorsLayer::permissive())
        .layer(TraceLayer::new_for_http())
        .with_state(state)
}

fn check_admin(headers: &HeaderMap, state: &AppState) -> bool {
    let provided = headers
        .get("authorization")
        .and_then(|v| v.to_str().ok())
        .and_then(|s| s.strip_prefix("Bearer "))
        .or_else(|| headers.get("x-admin-token").and_then(|v| v.to_str().ok()))
        .unwrap_or("");
    let expected = state.config.admin_token.as_bytes();
    let got = provided.as_bytes();
    if got.len() != expected.len() || expected.is_empty() {
        return false;
    }
    let mut diff: u8 = 0;
    for (a, b) in got.iter().zip(expected.iter()) {
        diff |= a ^ b;
    }
    diff == 0
}

fn unauthorized_json() -> impl IntoResponse {
    (
        StatusCode::UNAUTHORIZED,
        Json(serde_json::json!({ "error": "Ungültiges Admin-Token" })),
    )
}

async fn health_handler() -> Json<HealthResponse> {
    Json(HealthResponse {
        status: "ok",
        service: "aoe-server",
        version: env!("CARGO_PKG_VERSION"),
        protocol_version: aoe_protocol::PROTOCOL_VERSION,
    })
}

async fn status_handler(State(state): State<AppState>) -> impl IntoResponse {
    let snapshot = state.status_snapshot().await;
    let code = if snapshot.db_ready {
        StatusCode::OK
    } else {
        StatusCode::SERVICE_UNAVAILABLE
    };
    (code, Json(snapshot))
}

async fn leaderboard_handler(
    State(state): State<AppState>,
    Query(q): Query<LeaderboardQuery>,
) -> impl IntoResponse {
    match state.db.get_leaderboard(q.limit.unwrap_or(20)).await {
        Ok(entries) => (StatusCode::OK, Json(entries)).into_response(),
        Err(e) => (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(serde_json::json!({ "error": e.to_string() })),
        )
            .into_response(),
    }
}

async fn lobbies_handler(State(state): State<AppState>) -> impl IntoResponse {
    Json(state.list_lobbies().await)
}

async fn matches_handler(
    State(state): State<AppState>,
    Query(q): Query<LeaderboardQuery>,
) -> impl IntoResponse {
    match state
        .db
        .get_match_history(None, q.limit.unwrap_or(25))
        .await
    {
        Ok(rows) => (StatusCode::OK, Json(rows)).into_response(),
        Err(e) => (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(serde_json::json!({ "error": e.to_string() })),
        )
            .into_response(),
    }
}

async fn admin_overview_handler(
    headers: HeaderMap,
    State(state): State<AppState>,
) -> impl IntoResponse {
    if !check_admin(&headers, &state) {
        return unauthorized_json().into_response();
    }
    (StatusCode::OK, Json(state.admin_overview_json().await)).into_response()
}

async fn admin_users_handler(
    headers: HeaderMap,
    State(state): State<AppState>,
) -> impl IntoResponse {
    if !check_admin(&headers, &state) {
        return unauthorized_json().into_response();
    }
    match state.db.admin_list_users().await {
        Ok(users) => (StatusCode::OK, Json(users)).into_response(),
        Err(e) => (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(serde_json::json!({ "error": e.to_string() })),
        )
            .into_response(),
    }
}

async fn admin_ban_user_handler(
    headers: HeaderMap,
    State(state): State<AppState>,
    Path(id): Path<i64>,
    Json(body): Json<BanBody>,
) -> impl IntoResponse {
    if !check_admin(&headers, &state) {
        return unauthorized_json().into_response();
    }
    match state.db.admin_set_ban(id, body.banned, &body.reason).await {
        Ok(()) => {
            if body.banned {
                let msg = if body.reason.trim().is_empty() {
                    "Dein Konto wurde gesperrt.".to_string()
                } else {
                    format!("Dein Konto wurde gesperrt: {}", body.reason.trim())
                };
                state.admin_kick_user(id, &msg).await;
            }
            (StatusCode::OK, Json(serde_json::json!({ "ok": true }))).into_response()
        }
        Err(e) => (
            StatusCode::BAD_REQUEST,
            Json(serde_json::json!({ "error": e.to_string() })),
        )
            .into_response(),
    }
}

async fn admin_kick_user_handler(
    headers: HeaderMap,
    State(state): State<AppState>,
    Path(id): Path<i64>,
    Json(body): Json<KickBody>,
) -> impl IntoResponse {
    if !check_admin(&headers, &state) {
        return unauthorized_json().into_response();
    }
    let kicked = state.admin_kick_user(id, &body.reason).await;
    (
        StatusCode::OK,
        Json(serde_json::json!({ "kicked": kicked })),
    )
        .into_response()
}

async fn admin_reset_password_handler(
    headers: HeaderMap,
    State(state): State<AppState>,
    Path(id): Path<i64>,
    Json(body): Json<ResetPasswordBody>,
) -> impl IntoResponse {
    if !check_admin(&headers, &state) {
        return unauthorized_json().into_response();
    }
    match state.db.admin_reset_password(id, &body.new_password).await {
        Ok(()) => {
            state
                .admin_kick_user(
                    id,
                    "Dein Passwort wurde vom Admin zurückgesetzt. Bitte neu anmelden.",
                )
                .await;
            (StatusCode::OK, Json(serde_json::json!({ "ok": true }))).into_response()
        }
        Err(e) => (
            StatusCode::BAD_REQUEST,
            Json(serde_json::json!({ "error": e.to_string() })),
        )
            .into_response(),
    }
}

async fn admin_delete_user_handler(
    headers: HeaderMap,
    State(state): State<AppState>,
    Path(id): Path<i64>,
) -> impl IntoResponse {
    if !check_admin(&headers, &state) {
        return unauthorized_json().into_response();
    }
    state
        .admin_kick_user(id, "Dein Konto wurde gelöscht.")
        .await;
    match state.db.admin_delete_user(id).await {
        Ok(()) => (StatusCode::OK, Json(serde_json::json!({ "ok": true }))).into_response(),
        Err(e) => (
            StatusCode::BAD_REQUEST,
            Json(serde_json::json!({ "error": e.to_string() })),
        )
            .into_response(),
    }
}

async fn admin_close_lobby_handler(
    headers: HeaderMap,
    State(state): State<AppState>,
    Path(id): Path<String>,
) -> impl IntoResponse {
    if !check_admin(&headers, &state) {
        return unauthorized_json().into_response();
    }
    let closed = state.admin_close_lobby(&id).await;
    (
        StatusCode::OK,
        Json(serde_json::json!({ "closed": closed })),
    )
        .into_response()
}

async fn admin_notice_handler(
    headers: HeaderMap,
    State(state): State<AppState>,
    Json(body): Json<NoticeBody>,
) -> impl IntoResponse {
    if !check_admin(&headers, &state) {
        return unauthorized_json().into_response();
    }
    let sent = state.admin_broadcast_notice(body.message.trim()).await;
    (StatusCode::OK, Json(serde_json::json!({ "sent": sent }))).into_response()
}

async fn ws_upgrade_handler(
    ws: WebSocketUpgrade,
    State(state): State<AppState>,
) -> impl IntoResponse {
    ws.on_upgrade(move |socket| handle_socket(socket, state))
}

async fn admin_page_handler() -> Html<&'static str> {
    Html(ADMIN_HTML)
}

const ADMIN_HTML: &str = r#"<!DOCTYPE html>
<html lang="de"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>AoE 1 Remake — Server Admin</title>
<style>
  :root{--bg:#12100d;--card:#1b1813;--line:#4a3c22;--gold:#e6c15a;--txt:#ece4d0;--mut:#9f9682;--ok:#4ad16a;--err:#e55a4f}
  *{box-sizing:border-box} body{margin:0;font-family:system-ui,sans-serif;background:var(--bg);color:var(--txt);padding:20px}
  h1,h2{color:var(--gold);margin:0 0 12px} h1{font-size:22px} h2{font-size:16px}
  .card{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:16px;margin-bottom:16px}
  .row{display:flex;gap:8px;flex-wrap:wrap;align-items:center}
  input,button{background:#0f0d0a;color:var(--txt);border:1px solid var(--line);border-radius:6px;padding:8px 10px;font-size:13px}
  button{cursor:pointer;background:#2b2316;border-color:var(--gold)} button:hover{background:#3c301c}
  button.red{border-color:var(--err);color:#ffb3ad} button.green{border-color:var(--ok);color:#a9f3ba}
  table{width:100%;border-collapse:collapse;font-size:13px;margin-top:8px}
  th,td{text-align:left;padding:7px 8px;border-bottom:1px solid #2c251a} th{color:var(--gold)}
  .pill{display:inline-block;padding:2px 8px;border-radius:99px;font-size:11px;border:1px solid var(--line)}
  .ok{color:var(--ok);border-color:var(--ok)} .bad{color:var(--err);border-color:var(--err)}
  #msg{font-size:13px;color:var(--gold);min-height:18px;margin-bottom:8px}
</style></head><body>
<h1>⚔ AoE 1 Remake — Server Administration</h1>
<div id="msg"></div>
<div id="loginBox" class="card">
  <h2>Admin-Anmeldung</h2>
  <div class="row">
    <input id="tok" type="password" placeholder="AOE_ADMIN_TOKEN" style="min-width:280px">
    <button onclick="login()">Anmelden</button>
  </div>
</div>
<div id="app" style="display:none">
  <div class="card">
    <div class="row" style="justify-content:space-between">
      <div id="stats" style="font-size:13px;color:var(--mut)">Lade...</div>
      <div class="row"><button onclick="refresh()">↻ Aktualisieren</button><button class="red" onclick="logout()">Abmelden</button></div>
    </div>
    <div class="row" style="margin-top:10px">
      <input id="noticeTxt" placeholder="System-Nachricht an alle Online-Spieler..." style="flex:1;min-width:240px">
      <button onclick="sendNotice()">Senden</button>
    </div>
  </div>
  <div class="card"><h2>Online-Spieler & Offene Lobbys</h2><div id="onlineBox"></div><div id="lobbyBox"></div></div>
  <div class="card">
    <div class="row" style="justify-content:space-between;margin-bottom:8px">
      <h2 style="margin:0">Benutzerverwaltung</h2>
      <div class="row">
        <button onclick="copyUsersMarkdown(true)">📋 Ausgewählte als Markdown</button>
        <button onclick="copyUsersMarkdown(false)">📋 Alle als Markdown</button>
      </div>
    </div>
    <table><thead><tr><th style="width:28px"><input type="checkbox" id="selAllUsers" title="Alle auswählen" onchange="toggleAllUsers(this.checked)"></th><th>ID</th><th>Name</th><th>Spiele/Siege</th><th>Siegrate</th><th>Spielzeit</th><th>Status</th><th>Aktionen</th></tr></thead><tbody id="usersTbl"></tbody></table>
  </div>
  <div class="card"><h2>Letzte Matches</h2><table><thead><tr><th>Start</th><th>Karte</th><th>Dauer</th><th>Sieger</th></tr></thead><tbody id="matchTbl"></tbody></table></div>
</div>
<script>
const api=(p,opt={})=>fetch(p,{...opt,headers:{'Content-Type':'application/json','Authorization':'Bearer '+(sessionStorage.getItem('aoe_tok')||''),...(opt.headers||{})}});
const say=t=>document.getElementById('msg').textContent=t;
function login(){sessionStorage.setItem('aoe_tok',document.getElementById('tok').value.trim());refresh();}
function logout(){sessionStorage.removeItem('aoe_tok');location.reload();}
function fmtT(s){const m=Math.floor(s/60);const h=Math.floor(m/60);return h?`${h}h ${m%60}m`:`${m}m ${s%60}s`;}
let cachedUsers=[];
const selectedUserIds=new Set();
function toggleUserSel(id,checked){if(checked)selectedUserIds.add(id);else selectedUserIds.delete(id);}
function toggleAllUsers(checked){selectedUserIds.clear();if(checked)cachedUsers.forEach(u=>selectedUserIds.add(u.id));document.querySelectorAll('.usr-chk').forEach(c=>c.checked=checked);}
function userStatusTxt(u){return u.banned?'Gebannt':u.must_change_password?'PW-Wechsel':'Aktiv';}
function userWinRate(u){return u.matches_played>0?Math.round((u.wins/u.matches_played)*100)+'%':'–';}
function formatUsersMarkdown(list){
  const lines=['| ID | Spieler | Spiele | Siege | Siegrate | Spielzeit | Status |','|---:|---|---:|---:|---:|---:|---|'];
  for(const u of list){
    const name=String(u.username||'').replace(/\|/g,'\\|');
    lines.push(`| ${u.id} | ${name} | ${u.matches_played} | ${u.wins} | ${userWinRate(u)} | ${fmtT(u.total_playtime_secs)} | ${userStatusTxt(u)} |`);
  }
  return lines.join('\n');
}
async function copyText(txt,label){
  try{await navigator.clipboard.writeText(txt);say(`✓ ${label} in die Zwischenablage kopiert!`);}
  catch(_){const ta=document.createElement('textarea');ta.value=txt;document.body.appendChild(ta);ta.select();document.execCommand('copy');ta.remove();say(`✓ ${label} in die Zwischenablage kopiert!`);}
}
function copyUsersMarkdown(onlySelected){
  const list=onlySelected?cachedUsers.filter(u=>selectedUserIds.has(u.id)):cachedUsers;
  if(!list.length){say(onlySelected?'Bitte zuerst mindestens einen Spieler auswählen!':'Keine Spieler vorhanden.');return;}
  copyText(formatUsersMarkdown(list),`${list.length} Spielerstatistik(en) als Markdown`);
}
function copySingleUserMarkdown(id){
  const u=cachedUsers.find(x=>x.id===id);
  if(!u)return;
  copyText(formatUsersMarkdown([u]),`Statistik für "${u.username}" als Markdown`);
}
async function refresh(){
  const r=await api('/api/v1/admin/overview');
  if(r.status===401){say('Ungültiges Token.');document.getElementById('loginBox').style.display='block';document.getElementById('app').style.display='none';return;}
  const ov=await r.json();
  document.getElementById('loginBox').style.display='none';document.getElementById('app').style.display='block';
  document.getElementById('stats').textContent=`Version ${ov.version} · Protokoll v${ov.protocol_version} · Uptime ${fmtT(ov.uptime_secs)} · Verbindungen: ${ov.online_connections} · Aktive Matches: ${ov.active_matches}`;
  document.getElementById('onlineBox').innerHTML='<b>Online:</b> '+(ov.online_users.length?ov.online_users.map(u=>`${u.username} (#${u.user_id}${u.in_match?' · Match':u.lobby_id?' · Lobby '+u.lobby_id:''})`).join(', '):'niemand');
  document.getElementById('lobbyBox').innerHTML='<table><thead><tr><th>ID</th><th>Name</th><th>Spieler</th><th>Karte</th><th>Status</th><th></th></tr></thead><tbody>'+ov.lobbies.map(l=>`<tr><td>${l.lobby_id}</td><td>${l.name}</td><td>${l.players}/${l.max_players}</td><td>${l.map_size}</td><td>${l.in_progress?'Läuft':'Offen'}</td><td><button class="red" onclick="closeLobby('${l.lobby_id}')">Schließen</button></td></tr>`).join('')+'</tbody></table>';
  const ur=await api('/api/v1/admin/users');const users=await ur.json();
  cachedUsers=users;
  document.getElementById('usersTbl').innerHTML=users.map(u=>`<tr><td><input type="checkbox" class="usr-chk" ${selectedUserIds.has(u.id)?'checked':''} onchange="toggleUserSel(${u.id},this.checked)"></td><td>${u.id}</td><td>${u.username}</td><td>${u.matches_played} / ${u.wins}</td><td>${userWinRate(u)}</td><td>${fmtT(u.total_playtime_secs)}</td><td>${u.banned?'<span class="pill bad">Gebannt</span>':u.must_change_password?'<span class="pill">PW-Wechsel</span>':'<span class="pill ok">Aktiv</span>'}</td><td class="row"><button onclick="copySingleUserMarkdown(${u.id})" title="Als Markdown kopieren">📋 MD</button><button onclick="kickUser(${u.id})">Kicken</button><button onclick="resetPw(${u.id},'${u.username}')">PW Reset</button>${u.banned?`<button class="green" onclick="setBan(${u.id},false)">Entbannen</button>`:`<button class="red" onclick="setBan(${u.id},true)">Bannen</button>`}<button class="red" onclick="delUser(${u.id},'${u.username}')">Löschen</button></td></tr>`).join('');
  const mr=await api('/api/v1/admin/matches?limit=20');const matches=await mr.json();
  document.getElementById('matchTbl').innerHTML=matches.map(m=>`<tr><td>${(m.started_at||'').slice(0,16).replace('T',' ')}</td><td>${m.map_type} · ${m.map_size}</td><td>${fmtT(m.duration_secs)}</td><td>${m.winner_team?'Team '+m.winner_team:'-'}</td></tr>`).join('');
  say('');
}
async function kickUser(id){const reason=prompt('Kick-Grund:','Vom Admin entfernt.')||'';await api(`/api/v1/admin/users/${id}/kick`,{method:'POST',body:JSON.stringify({reason})});say('Spieler gekickt.');refresh();}
async function setBan(id,banned){const reason=banned?(prompt('Bann-Grund:','Regelverstoß')||''):'';await api(`/api/v1/admin/users/${id}/ban`,{method:'POST',body:JSON.stringify({banned,reason})});say(banned?'Benutzer gebannt.':'Benutzer entbannt.');refresh();}
async function resetPw(id,name){const np=prompt(`Neues temporäres Passwort für ${name} (mind. 6 Zeichen):`,'');if(!np)return;const r=await api(`/api/v1/admin/users/${id}/reset-password`,{method:'POST',body:JSON.stringify({new_password:np})});say(r.ok?'Passwort zurückgesetzt (Wechsel beim nächsten Login erzwungen).':'Fehler beim Zurücksetzen.');refresh();}
async function delUser(id,name){if(!confirm(`Benutzer "${name}" endgültig löschen?`))return;await api(`/api/v1/admin/users/${id}`,{method:'DELETE'});say('Benutzer gelöscht.');refresh();}
async function closeLobby(id){await api(`/api/v1/admin/lobbies/${id}`,{method:'DELETE'});say('Lobby geschlossen.');refresh();}
async function sendNotice(){const msg=document.getElementById('noticeTxt').value.trim();if(!msg)return;const r=await api('/api/v1/admin/notice',{method:'POST',body:JSON.stringify({message:msg})});const d=await r.json();document.getElementById('noticeTxt').value='';say(`Nachricht an ${d.sent} Spieler gesendet.`);}
if(sessionStorage.getItem('aoe_tok'))refresh();
</script></body></html>"#;
