-- ====================================================================
-- V4: Per-chat appearance, multi-pinned messages, file links, call liveness
-- Idempotent migration safe for existing Supabase PostgreSQL databases
-- ====================================================================

-- 1. Per-user, per-conversation wallpaper & chat accent colors
ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS wallpaper_type VARCHAR(30) NOT NULL DEFAULT 'DEFAULT';
ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS wallpaper_value TEXT;
ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS chat_accent_color VARCHAR(30);

-- 2. Multi-pinned message tracking & attachment ID linkage on messages
ALTER TABLE messages ADD COLUMN IF NOT EXISTS is_pinned BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS pinned_at TIMESTAMP WITH TIME ZONE;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS pinned_by_id UUID;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS file_id UUID;

CREATE INDEX IF NOT EXISTS idx_messages_conv_pinned
    ON messages(conversation_id, pinned_at DESC)
    WHERE is_pinned = TRUE;

CREATE INDEX IF NOT EXISTS idx_messages_file_id
    ON messages(file_id)
    WHERE file_id IS NOT NULL;

-- Backfill any existing conversations.pinned_message_id into messages.is_pinned
UPDATE messages m
SET is_pinned = TRUE,
    pinned_at = COALESCE(m.pinned_at, m.created_at, NOW())
FROM conversations c
WHERE c.pinned_message_id = m.id
  AND COALESCE(m.is_pinned, FALSE) = FALSE
  AND COALESCE(m.is_deleted, FALSE) = FALSE;

-- 3. Call session receiver avatar + liveness heartbeat & active-status index
ALTER TABLE call_sessions ADD COLUMN IF NOT EXISTS receiver_avatar_url TEXT;
ALTER TABLE call_sessions ADD COLUMN IF NOT EXISTS last_heartbeat_at TIMESTAMP WITH TIME ZONE;

CREATE INDEX IF NOT EXISTS idx_call_sessions_active_status
    ON call_sessions(status, started_at)
    WHERE status IN ('RINGING', 'ACCEPTED', 'CONNECTED');
