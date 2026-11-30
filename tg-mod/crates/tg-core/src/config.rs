use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(default)]
pub struct VisualNftGift {
    pub id: String,
    pub slug: String,
    pub title: String,
    pub symbol: String,
    pub number: u32,
    pub total_supply: u32,
    pub model_name: String,
    pub backdrop_name: String,
    pub symbol_name: String,
    pub rarity_permille: u16,
    pub center_hex: String,
    pub edge_hex: String,
    pub accent_hex: String,
    pub text_hex: String,
    pub sticker_file_id: i32,
    pub sticker_remote_id: String,
    pub sticker_local_path: String,
    pub sticker_format: String,
    pub symbol_file_id: i32,
    pub symbol_local_path: String,
    pub pinned: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct AyuModConfig {
    // Ghost Mode & AyuGram
    pub ghost_dont_read_messages: bool,
    pub ghost_dont_send_typing: bool,
    pub ghost_hide_online: bool,
    pub ghost_dont_read_stories: bool,
    pub ghost_read_on_reply: bool,
    pub anti_delete: bool,
    pub save_edit_history: bool,
    pub save_ttl_media: bool,
    pub disable_ads: bool,

    // Visual Profile (Local-only)
    pub custom_phone_enabled: bool,
    pub custom_phone: String,
    pub local_premium_badge: bool,
    pub local_verified_badge: bool,
    pub custom_bio_override_enabled: bool,
    pub custom_bio: String,
    pub custom_emoji_status: String,
    pub visual_gifts: Vec<VisualNftGift>,

    // Full Theme & UI Customization
    pub theme_preset: String,
    pub accent_hex: String,
    pub bg_top_hex: String,
    pub bg_bottom_hex: String,
    pub outgoing_top_hex: String,
    pub outgoing_bottom_hex: String,
    pub outgoing_text_hex: String,
    pub incoming_bg_hex: String,
    pub incoming_text_hex: String,
    pub bubble_radius: f64,
    pub avatar_radius_ratio: f64,
    pub font_size: f64,
    pub bubble_glass_opacity: f64,
    pub compact_chat_list: bool,
    pub hide_stories_bar: bool,

    // Full Animation Studio
    pub anim_speed: f64,
    pub spring_response: f64,
    pub spring_damping: f64,
    pub message_anim: String,
    pub gift_anim: String,
    pub hero_parallax: bool,
    pub tab_bounce: bool,

    // Pixel Racer disguised launcher PIN (Red Car)
    pub game_pin: String,
}

impl Default for AyuModConfig {
    fn default() -> Self {
        Self {
            ghost_dont_read_messages: true,
            ghost_dont_send_typing: true,
            ghost_hide_online: true,
            ghost_dont_read_stories: true,
            ghost_read_on_reply: false,
            anti_delete: true,
            save_edit_history: true,
            save_ttl_media: true,
            disable_ads: true,

            custom_phone_enabled: false,
            custom_phone: "+888 0777 0001".to_string(),
            local_premium_badge: false,
            local_verified_badge: false,
            custom_bio_override_enabled: false,
            custom_bio: String::new(),
            custom_emoji_status: String::new(),
            visual_gifts: Vec::new(),

            theme_preset: "Telegram iOS".to_string(),
            accent_hex: "#007AFF".to_string(),
            bg_top_hex: "#000000".to_string(),
            bg_bottom_hex: "#000000".to_string(),
            outgoing_top_hex: "#007AFF".to_string(),
            outgoing_bottom_hex: "#005EC4".to_string(),
            outgoing_text_hex: "#FFFFFF".to_string(),
            incoming_bg_hex: "#1C1C1E".to_string(),
            incoming_text_hex: "#FFFFFF".to_string(),
            bubble_radius: 17.0,
            avatar_radius_ratio: 0.5,
            font_size: 16.0,
            bubble_glass_opacity: 1.0,
            compact_chat_list: false,
            hide_stories_bar: false,

            anim_speed: 1.0,
            spring_response: 0.32,
            spring_damping: 0.86,
            message_anim: "slide_pop".to_string(),
            gift_anim: "holo_orbit".to_string(),
            hero_parallax: true,
            tab_bounce: false,

            game_pin: "210910".to_string(),
        }
    }
}
