-- ====================================================================
-- POSTGRESQL SCHEMA FOR NEXT-GEN CHAT APPLICATION (SUPABASE POSTGRESQL DATABASE)
-- Supports: Messaging, Safety Guardian, Dynamic Identity, Calling & File Organization
-- ====================================================================

-- 1. Enable UUID Extension
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- 2. USERS TABLE
CREATE TABLE IF NOT EXISTS users (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    username VARCHAR(50) UNIQUE NOT NULL,
    display_name VARCHAR(100) NOT NULL,
    email VARCHAR(255) UNIQUE,
    password TEXT,
    phone VARCHAR(30) UNIQUE,
    avatar_url TEXT,
    bio TEXT,
    status_message VARCHAR(150) DEFAULT 'Available',
    safety_score INT DEFAULT 100,
    theme_preference VARCHAR(50) DEFAULT 'dark_cyber',
    app_icon_preference VARCHAR(50) DEFAULT 'cyber_pulse',
    software_name VARCHAR(150) DEFAULT 'Whisper',
    custom_logo_url TEXT,
    is_admin BOOLEAN DEFAULT FALSE,
    is_verified BOOLEAN DEFAULT FALSE,
    is_private BOOLEAN DEFAULT FALSE,
    token_valid_after TIMESTAMP WITH TIME ZONE,
    last_seen TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- 3. USER SESSIONS (Safety Guardian & Multi-device tracking)
CREATE TABLE IF NOT EXISTS user_sessions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    device_name VARCHAR(100) NOT NULL,
    device_os VARCHAR(50) NOT NULL,
    client_type VARCHAR(50) DEFAULT 'Flutter Web',
    ip_address VARCHAR(45) NOT NULL,
    location_estimate VARCHAR(100) DEFAULT 'Unknown Location',
    is_current BOOLEAN DEFAULT FALSE,
    is_blocked BOOLEAN DEFAULT FALSE,
    last_active TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- 4. CONVERSATIONS TABLE (1:1 and Group Chats)
CREATE TABLE IF NOT EXISTS conversations (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    title VARCHAR(150),
    is_group BOOLEAN DEFAULT FALSE,
    avatar_url TEXT,
    created_by UUID REFERENCES users(id) ON DELETE SET NULL,
    participant1_id UUID REFERENCES users(id) ON DELETE SET NULL,
    participant1_name VARCHAR(100),
    participant1_avatar TEXT,
    participant2_id UUID REFERENCES users(id) ON DELETE SET NULL,
    participant2_name VARCHAR(100),
    participant2_avatar TEXT,
    description TEXT,
    group_admin_ids TEXT,
    participant_ids TEXT,
    pinned_message_id UUID,
    last_message_preview TEXT,
    last_message_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- 5. CONVERSATION MEMBERS TABLE (Per-user Pin, Mute, Archive & Read Cursor)
CREATE TABLE IF NOT EXISTS conversation_members (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    role VARCHAR(20) DEFAULT 'MEMBER', -- OWNER, ADMIN, MEMBER
    muted BOOLEAN NOT NULL DEFAULT FALSE,
    muted_until TIMESTAMP WITH TIME ZONE,
    pinned BOOLEAN NOT NULL DEFAULT FALSE,
    pinned_at TIMESTAMP WITH TIME ZONE,
    archived BOOLEAN NOT NULL DEFAULT FALSE,
    archived_at TIMESTAMP WITH TIME ZONE,
    last_read_at TIMESTAMP WITH TIME ZONE,
    last_read_message_id UUID,
    wallpaper_type VARCHAR(30) NOT NULL DEFAULT 'DEFAULT',
    wallpaper_value TEXT,
    chat_accent_color VARCHAR(30),
    joined_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    UNIQUE(conversation_id, user_id)
);

-- 6. MESSAGES TABLE
CREATE TABLE IF NOT EXISTS messages (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    sender_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    sender_name VARCHAR(100),
    sender_avatar_url TEXT,
    content TEXT NOT NULL,
    type VARCHAR(30) DEFAULT 'TEXT', -- TEXT, IMAGE, AUDIO, VIDEO, FILE, SYSTEM
    media_url TEXT,
    media_public_id TEXT, -- Cloudinary public_id
    media_bytes BIGINT,
    file_id UUID,
    reply_to_id UUID REFERENCES messages(id) ON DELETE SET NULL,
    is_edited BOOLEAN DEFAULT FALSE,
    edited_at TIMESTAMP WITH TIME ZONE,
    is_deleted BOOLEAN DEFAULT FALSE,
    deleted_for_user_ids TEXT DEFAULT '',
    is_pinned BOOLEAN NOT NULL DEFAULT FALSE,
    pinned_at TIMESTAMP WITH TIME ZONE,
    pinned_by_id UUID,
    safety_flagged BOOLEAN DEFAULT FALSE,
    delivery_status VARCHAR(20) DEFAULT 'SENT', -- SENT, DELIVERED, READ
    is_forwarded BOOLEAN NOT NULL DEFAULT FALSE,
    forwarded_from_message_id UUID,
    forwarded_from_user_id UUID,
    forwarded_from_name VARCHAR(100),
    client_request_id VARCHAR(120),
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- 7. MESSAGE REACTIONS
CREATE TABLE IF NOT EXISTS message_reactions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    message_id UUID NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    emoji VARCHAR(32) NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    UNIQUE(message_id, user_id, emoji)
);

-- 7B. MESSAGE READ RECEIPTS
CREATE TABLE IF NOT EXISTS message_read_receipts (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    message_id UUID NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
    conversation_id UUID NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    delivered_at TIMESTAMP WITH TIME ZONE,
    read_at TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    UNIQUE(message_id, user_id)
);

-- 8. SMART SAFETY GUARDIAN EVENTS
CREATE TABLE IF NOT EXISTS safety_events (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    event_type VARCHAR(50) NOT NULL, -- SUSPICIOUS_LOGIN, MALICIOUS_LINK, SESSION_TERMINATED, PERMISSION_ALERT, UNKNOWN_DEVICE
    severity VARCHAR(20) DEFAULT 'LOW', -- LOW, MEDIUM, HIGH, CRITICAL
    description TEXT NOT NULL,
    ip_address VARCHAR(45),
    metadata_json TEXT DEFAULT '{}',
    is_acknowledged BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- 9. PLAYTOGETHER GAME ROOMS (Chess, Ludo, Snakes & Ladders)
CREATE TABLE IF NOT EXISTS game_rooms (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    game_type VARCHAR(30) NOT NULL, -- CHESS, LUDO, SNAKES_AND_LADDERS
    status VARCHAR(20) DEFAULT 'ACTIVE', -- WAITING, ACTIVE, FINISHED, ABANDONED
    player_white_id UUID REFERENCES users(id) ON DELETE SET NULL, -- Player 1 / Host
    player_black_id UUID REFERENCES users(id) ON DELETE SET NULL, -- Player 2
    turn_user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    winner_user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    state_json TEXT DEFAULT '{}',
    move_history_json TEXT DEFAULT '[]',
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- 10. CALL SESSIONS (Audio & Video WebRTC Calls)
CREATE TABLE IF NOT EXISTS call_sessions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    caller_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    caller_name VARCHAR(100),
    caller_avatar_url TEXT,
    receiver_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    receiver_name VARCHAR(100),
    receiver_avatar_url TEXT,
    call_type VARCHAR(20) DEFAULT 'AUDIO',
    status VARCHAR(30) DEFAULT 'RINGING',
    started_at TIMESTAMP WITH TIME ZONE,
    answered_at TIMESTAMP WITH TIME ZONE,
    ended_at TIMESTAMP WITH TIME ZONE,
    last_heartbeat_at TIMESTAMP WITH TIME ZONE,
    duration_seconds INT DEFAULT 0,
    termination_reason VARCHAR(50),
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- 11. SYSTEM BRANDING & CUSTOMIZATION
CREATE TABLE IF NOT EXISTS system_branding (
    id VARCHAR(50) PRIMARY KEY DEFAULT 'default',
    software_name VARCHAR(150) DEFAULT 'Whisper',
    custom_logo_url TEXT,
    theme_preference VARCHAR(50) DEFAULT 'obsidianCyber',
    app_icon_preference VARCHAR(50) DEFAULT 'whisper',
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- 12. FILE METADATA (Authorized Attachment Storage)
CREATE TABLE IF NOT EXISTS file_metadata (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID REFERENCES conversations(id) ON DELETE CASCADE,
    message_id UUID REFERENCES messages(id) ON DELETE SET NULL,
    uploader_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    uploader_name VARCHAR(100),
    original_filename VARCHAR(255) NOT NULL,
    display_name VARCHAR(255) NOT NULL,
    content_type VARCHAR(150) NOT NULL,
    file_extension VARCHAR(30),
    file_category VARCHAR(30) NOT NULL,
    file_size BIGINT NOT NULL DEFAULT 0,
    cloudinary_public_id VARCHAR(500),
    cloudinary_resource_type VARCHAR(30) DEFAULT 'raw',
    cloudinary_url TEXT NOT NULL,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_file_metadata_conv_created ON file_metadata(conversation_id, created_at DESC) WHERE is_deleted = FALSE;
CREATE INDEX IF NOT EXISTS idx_file_metadata_uploader ON file_metadata(uploader_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_file_metadata_message ON file_metadata(message_id);
CREATE INDEX IF NOT EXISTS idx_messages_conv_pinned ON messages(conversation_id, pinned_at DESC) WHERE is_pinned = TRUE;
CREATE INDEX IF NOT EXISTS idx_messages_file_id ON messages(file_id) WHERE file_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_call_sessions_active_status ON call_sessions(status, started_at) WHERE status IN ('RINGING', 'ACCEPTED', 'CONNECTED');

-- ====================================================================
-- INDEXES FOR MAXIMUM QUERY PERFORMANCE
-- ====================================================================
CREATE INDEX IF NOT EXISTS idx_messages_conversation ON messages(conversation_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_conv_members_user ON conversation_members(user_id);
CREATE INDEX IF NOT EXISTS idx_safety_events_user ON safety_events(user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_game_rooms_conversation ON game_rooms(conversation_id);
CREATE INDEX IF NOT EXISTS idx_user_sessions_user ON user_sessions(user_id);
CREATE INDEX IF NOT EXISTS idx_call_sessions_conv ON call_sessions(conversation_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_call_sessions_caller ON call_sessions(caller_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_call_sessions_receiver ON call_sessions(receiver_id, created_at DESC);


