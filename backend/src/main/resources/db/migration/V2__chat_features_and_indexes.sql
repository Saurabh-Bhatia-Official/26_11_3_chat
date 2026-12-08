-- ====================================================================
-- V2: Pin/Mute/Archive, Read Receipts, Reactions, Forwarding, Search Indexes
-- Idempotent migration safe for existing Supabase PostgreSQL databases
-- ====================================================================

CREATE EXTENSION IF NOT EXISTS "pg_trgm";

-- 1. Ensure user & conversation columns exist on legacy databases
ALTER TABLE users ADD COLUMN IF NOT EXISTS password TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS software_name VARCHAR(150) DEFAULT 'Whisper';
ALTER TABLE users ADD COLUMN IF NOT EXISTS custom_logo_url TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS is_private BOOLEAN DEFAULT FALSE;

ALTER TABLE conversations ADD COLUMN IF NOT EXISTS description TEXT;
ALTER TABLE conversations ADD COLUMN IF NOT EXISTS group_admin_ids TEXT;
ALTER TABLE conversations ADD COLUMN IF NOT EXISTS participant_ids TEXT;

-- 2. Per-user conversation preferences (Pin, Mute, Archive, Read Cursor)
CREATE TABLE IF NOT EXISTS conversation_members (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    role VARCHAR(20) DEFAULT 'MEMBER',
    muted BOOLEAN NOT NULL DEFAULT FALSE,
    joined_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    UNIQUE(conversation_id, user_id)
);

ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS muted BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS muted_until TIMESTAMP WITH TIME ZONE;
ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS pinned BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS pinned_at TIMESTAMP WITH TIME ZONE;
ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS archived BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS archived_at TIMESTAMP WITH TIME ZONE;
ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS last_read_at TIMESTAMP WITH TIME ZONE;
ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS last_read_message_id UUID;

CREATE INDEX IF NOT EXISTS idx_conv_members_user_pinned_archived
    ON conversation_members(user_id, archived, pinned DESC, pinned_at DESC);
CREATE INDEX IF NOT EXISTS idx_conv_members_conv
    ON conversation_members(conversation_id);

-- 3. Messages forwarding & idempotency columns
ALTER TABLE messages ADD COLUMN IF NOT EXISTS deleted_for_user_ids TEXT DEFAULT '';
ALTER TABLE messages ADD COLUMN IF NOT EXISTS edited_at TIMESTAMP WITH TIME ZONE;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS is_forwarded BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS forwarded_from_message_id UUID;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS forwarded_from_user_id UUID;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS forwarded_from_name VARCHAR(100);
ALTER TABLE messages ADD COLUMN IF NOT EXISTS client_request_id VARCHAR(120);

CREATE UNIQUE INDEX IF NOT EXISTS idx_messages_idempotency
    ON messages(sender_id, conversation_id, client_request_id)
    WHERE client_request_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_messages_conversation_created
    ON messages(conversation_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_messages_content_trgm
    ON messages USING gin (lower(content) gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_conversations_title_trgm
    ON conversations USING gin (lower(coalesce(title, '')) gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_users_search_trgm
    ON users USING gin (lower(username || ' ' || display_name) gin_trgm_ops);

-- 4. Per-participant message read & delivery receipts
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

CREATE INDEX IF NOT EXISTS idx_mrr_conv_user_read
    ON message_read_receipts(conversation_id, user_id, read_at);
CREATE INDEX IF NOT EXISTS idx_mrr_message_read
    ON message_read_receipts(message_id, read_at);
CREATE INDEX IF NOT EXISTS idx_mrr_user
    ON message_read_receipts(user_id);

-- 5. Message reactions
CREATE TABLE IF NOT EXISTS message_reactions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    message_id UUID NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    emoji VARCHAR(32) NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    UNIQUE(message_id, user_id, emoji)
);

ALTER TABLE message_reactions ALTER COLUMN emoji TYPE VARCHAR(32);

CREATE INDEX IF NOT EXISTS idx_message_reactions_message
    ON message_reactions(message_id);
CREATE INDEX IF NOT EXISTS idx_message_reactions_user
    ON message_reactions(user_id);
