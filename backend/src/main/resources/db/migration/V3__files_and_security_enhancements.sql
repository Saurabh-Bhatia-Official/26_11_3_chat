-- ====================================================================
-- V3: File Management Metadata, Token Revocation, Pinned Messages, Indexes
-- Idempotent migration safe for Supabase PostgreSQL & H2 (PostgreSQL mode)
-- ====================================================================

ALTER TABLE users ADD COLUMN IF NOT EXISTS is_admin BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE users ADD COLUMN IF NOT EXISTS token_valid_after TIMESTAMP WITH TIME ZONE;

ALTER TABLE conversations ADD COLUMN IF NOT EXISTS pinned_message_id UUID;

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

CREATE INDEX IF NOT EXISTS idx_file_metadata_conv_created
    ON file_metadata(conversation_id, created_at DESC)
    WHERE is_deleted = FALSE;

CREATE INDEX IF NOT EXISTS idx_file_metadata_uploader
    ON file_metadata(uploader_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_file_metadata_message
    ON file_metadata(message_id);

CREATE INDEX IF NOT EXISTS idx_call_sessions_caller_created
    ON call_sessions(caller_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_call_sessions_receiver_created
    ON call_sessions(receiver_id, created_at DESC);
