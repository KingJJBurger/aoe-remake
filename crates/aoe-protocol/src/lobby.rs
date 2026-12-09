use serde::{Deserialize, Serialize};

/// Original AoE 1 (1997 / Rise of Rome) map sizes plus an extra-large 8-player arena.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum MapSize {
    /// Original Tiny (72x72)
    Tiny,
    /// Original Small (96x96)
    Small,
    /// Original Medium (120x120)
    Medium,
    /// Original Large (144x144)
    Large,
    /// Original Huge (200x200)
    Huge,
    /// Original Gigantic (240x240)
    Gigantic,
    /// Extra-Large 8-Player Arena (256x256) for spacious 8-player multiplayer matches
    XlArena,
}

impl MapSize {
    /// Returns map width and height in isometric tiles.
    #[must_use]
    pub const fn dimensions(self) -> (u16, u16) {
        match self {
            Self::Tiny => (72, 72),
            Self::Small => (96, 96),
            Self::Medium => (120, 120),
            Self::Large => (144, 144),
            Self::Huge => (200, 200),
            Self::Gigantic => (240, 240),
            Self::XlArena => (256, 256),
        }
    }

    /// Human-readable label for UI & stats.
    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Tiny => "Tiny (72x72)",
            Self::Small => "Small (96x96)",
            Self::Medium => "Medium (120x120)",
            Self::Large => "Large (144x144)",
            Self::Huge => "Huge (200x200)",
            Self::Gigantic => "Gigantic (240x240)",
            Self::XlArena => "XL 8-Player Arena (256x256)",
        }
    }
}

/// Classic 8-player AoE 1 color palette.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum PlayerColor {
    Blue = 0,
    Red = 1,
    Yellow = 2,
    Brown = 3,
    Orange = 4,
    Green = 5,
    Grey = 6,
    Cyan = 7,
}

impl PlayerColor {
    pub const ALL: [Self; 8] = [
        Self::Blue,
        Self::Red,
        Self::Yellow,
        Self::Brown,
        Self::Orange,
        Self::Green,
        Self::Grey,
        Self::Cyan,
    ];

    /// RGB color triple for placeholder sprites & UI badges.
    #[must_use]
    pub const fn rgb(self) -> [u8; 3] {
        match self {
            Self::Blue => [40, 100, 220],
            Self::Red => [210, 45, 45],
            Self::Yellow => [235, 205, 40],
            Self::Brown => [145, 90, 45],
            Self::Orange => [235, 135, 35],
            Self::Green => [45, 165, 65],
            Self::Grey => [155, 160, 170],
            Self::Cyan => [45, 195, 205],
        }
    }
}

/// Classic AoE 1 + Rise of Rome civilizations.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum CivilizationId {
    Greek = 0,
    Egyptian = 1,
    Babylonian = 2,
    Assyrian = 3,
    Minoan = 4,
    Hittite = 5,
    Phoenician = 6,
    Sumerian = 7,
    Persian = 8,
    Shang = 9,
    Yamato = 10,
    Choson = 11,
    Roman = 12,
    Carthaginian = 13,
    Palmyran = 14,
    Macedonian = 15,
}

/// Lobby match settings.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LobbyConfig {
    pub name: String,
    pub map_size: MapSize,
    /// Supported player count: 2..=8
    pub max_players: u8,
    /// Original AoE 1 default is 50; configurable up to 200 in lobby.
    pub pop_limit: u16,
    /// Optional explicit seed; server generates one if None.
    pub map_seed: Option<u64>,
}

impl Default for LobbyConfig {
    fn default() -> Self {
        Self {
            name: "AoE 1 Match".to_string(),
            map_size: MapSize::Medium,
            max_players: 8,
            pop_limit: 50,
            map_seed: None,
        }
    }
}

impl LobbyConfig {
    /// Clamps lobby parameters into valid protocol bounds.
    #[must_use]
    pub fn sanitized(mut self) -> Self {
        self.max_players = self.max_players.clamp(2, 8);
        self.pop_limit = self.pop_limit.clamp(25, 200);
        if self.name.trim().is_empty() {
            self.name = "AoE 1 Match".to_string();
        } else if self.name.len() > 64 {
            self.name.truncate(64);
        }
        self
    }
}

/// Player slot inside a waiting room.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LobbySlot {
    pub slot_index: u8,
    pub user_id: i64,
    pub username: String,
    pub color: PlayerColor,
    pub team: u8,
    pub civ: CivilizationId,
    pub ready: bool,
    pub is_host: bool,
}

/// Summary row shown in the lobby browser.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LobbySummary {
    pub lobby_id: String,
    pub name: String,
    pub host_username: String,
    pub map_size: MapSize,
    pub current_players: u8,
    pub max_players: u8,
    pub pop_limit: u16,
    pub in_progress: bool,
}

/// Full state of a single lobby room.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LobbyState {
    pub lobby_id: String,
    pub config: LobbyConfig,
    pub host_user_id: i64,
    pub slots: Vec<LobbySlot>,
    pub in_progress: bool,
}
