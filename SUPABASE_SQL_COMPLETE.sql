-- =============================================
-- RELY APPLICATION - COMPLETE SUPABASE SQL SCHEMA
-- Run this entire script in Supabase Dashboard -> SQL Editor.
-- Safe to re-run: drops and recreates public schema tables cleanly.
-- =============================================

-- =============================================
-- 1. EXTENSIONS
-- =============================================
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- =============================================
-- 2. CLEAN RESET OF PREVIOUS TABLES & TRIGGERS
-- =============================================
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
DROP FUNCTION IF EXISTS public.handle_new_auth_user() CASCADE;
DROP FUNCTION IF EXISTS public.handle_updated_at() CASCADE;
DROP FUNCTION IF EXISTS public.handle_updated_at_users() CASCADE;
DROP FUNCTION IF EXISTS public.handle_onboarding_completed() CASCADE;

DROP TABLE IF EXISTS public.user_sessions CASCADE;
DROP TABLE IF EXISTS public.emergency_events CASCADE;
DROP TABLE IF EXISTS public.check_ins CASCADE;
DROP TABLE IF EXISTS public.emergency_contacts CASCADE;
DROP TABLE IF EXISTS public.user_signup_history CASCADE;
DROP TABLE IF EXISTS public.user_login_history CASCADE;
DROP TABLE IF EXISTS public.users CASCADE;

-- =============================================
-- 3. USERS TABLE (extends Supabase auth.users)
-- =============================================
CREATE TABLE public.users (
  id UUID REFERENCES auth.users(id) ON DELETE CASCADE PRIMARY KEY,
  full_name TEXT,
  username TEXT UNIQUE NOT NULL,
  phone_number TEXT,
  email_verified BOOLEAN DEFAULT FALSE,
  onboarding_completed BOOLEAN DEFAULT FALSE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  last_login_at TIMESTAMPTZ,
  login_count INTEGER DEFAULT 0
);

ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view own profile" ON public.users
  FOR SELECT USING (auth.uid() = id);

CREATE POLICY "Users can insert own profile" ON public.users
  FOR INSERT WITH CHECK (auth.uid() = id);

CREATE POLICY "Users can update own profile" ON public.users
  FOR UPDATE USING (auth.uid() = id) WITH CHECK (auth.uid() = id);

-- =============================================
-- 4. LOGIN HISTORY TABLE
-- =============================================
CREATE TABLE public.user_login_history (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
  email VARCHAR(255) NOT NULL,
  login_status VARCHAR(50) NOT NULL, -- 'success', 'failed', 'blocked'
  ip_address INET,
  user_agent TEXT,
  error_message TEXT,
  attempted_at TIMESTAMPTZ DEFAULT NOW(),
  session_id UUID
);

ALTER TABLE public.user_login_history ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view own login history" ON public.user_login_history
  FOR SELECT USING (auth.uid() = user_id);

CREATE POLICY "Users can insert own login history" ON public.user_login_history
  FOR INSERT WITH CHECK (auth.uid() = user_id);

-- =============================================
-- 5. SIGNUP HISTORY TABLE
-- =============================================
CREATE TABLE public.user_signup_history (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  email VARCHAR(255) NOT NULL,
  username VARCHAR(255),
  signup_status VARCHAR(50) NOT NULL, -- 'success', 'failed', 'duplicate'
  ip_address INET,
  user_agent TEXT,
  validation_errors JSONB,
  signed_up_at TIMESTAMPTZ DEFAULT NOW(),
  account_activated BOOLEAN DEFAULT FALSE
);

ALTER TABLE public.user_signup_history ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view own signup history" ON public.user_signup_history
  FOR SELECT USING (auth.uid() = user_id);

CREATE POLICY "Allow signup history inserts" ON public.user_signup_history
  FOR INSERT WITH CHECK (auth.uid() = user_id OR user_id IS NULL);

-- =============================================
-- 6. EMERGENCY CONTACTS TABLE
-- =============================================
CREATE TABLE public.emergency_contacts (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
  name TEXT NOT NULL,
  phone_number TEXT NOT NULL,
  alert_type TEXT NOT NULL DEFAULT 'both' CHECK (alert_type IN ('call', 'sms', 'both')),
  is_primary BOOLEAN DEFAULT FALSE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.emergency_contacts ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view own contacts" ON public.emergency_contacts
  FOR SELECT USING (auth.uid() = user_id);

CREATE POLICY "Users can add own contacts" ON public.emergency_contacts
  FOR INSERT WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update own contacts" ON public.emergency_contacts
  FOR UPDATE USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can delete own contacts" ON public.emergency_contacts
  FOR DELETE USING (auth.uid() = user_id);

-- =============================================
-- 7. CHECK-INS TABLE
-- =============================================
CREATE TABLE public.check_ins (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
  note TEXT,
  start_time TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  duration INTEGER NOT NULL CHECK (duration > 0), -- in seconds
  status VARCHAR(50) NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'confirmed', 'escalated')),
  confirmed_at TIMESTAMPTZ,
  escalated_at TIMESTAMPTZ,
  expires_at TIMESTAMPTZ NOT NULL,
  location_latitude DECIMAL(10, 6),
  location_longitude DECIMAL(10, 6),
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.check_ins ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view own check-ins" ON public.check_ins
  FOR SELECT USING (auth.uid() = user_id);

CREATE POLICY "Users can insert own check-ins" ON public.check_ins
  FOR INSERT WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update own check-ins" ON public.check_ins
  FOR UPDATE USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can delete own check-ins" ON public.check_ins
  FOR DELETE USING (auth.uid() = user_id);

-- =============================================
-- 8. EMERGENCY EVENTS TABLE
-- =============================================
CREATE TABLE public.emergency_events (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
  contact_id UUID REFERENCES public.emergency_contacts(id) ON DELETE SET NULL,
  phone_number TEXT NOT NULL,
  event_type VARCHAR(50) NOT NULL DEFAULT 'sos' CHECK (event_type IN ('sos', 'check_in', 'duress', 'demo_test')),
  status VARCHAR(50) NOT NULL DEFAULT 'sent' CHECK (status IN ('sent', 'delivered', 'read', 'failed', 'expired', 'resolved')),
  location_latitude DECIMAL(10, 6),
  location_longitude DECIMAL(10, 6),
  location_accuracy DECIMAL(10, 2), -- in meters
  sent_to_contact_id UUID REFERENCES public.emergency_contacts(id) ON DELETE SET NULL,
  sent_at TIMESTAMPTZ DEFAULT NOW(),
  escalated_to_emergency_services BOOLEAN DEFAULT FALSE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.emergency_events ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view own emergency events" ON public.emergency_events
  FOR SELECT USING (auth.uid() = user_id);

CREATE POLICY "Users can insert own emergency events" ON public.emergency_events
  FOR INSERT WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update own emergency events" ON public.emergency_events
  FOR UPDATE USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

-- =============================================
-- 9. USER SESSIONS TABLE
-- =============================================
CREATE TABLE public.user_sessions (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
  session_token_hash VARCHAR(255) NOT NULL,
  device_name VARCHAR(255),
  ip_address INET,
  user_agent TEXT,
  is_active BOOLEAN DEFAULT TRUE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  last_used_at TIMESTAMPTZ DEFAULT NOW(),
  expires_at TIMESTAMPTZ NOT NULL
);

ALTER TABLE public.user_sessions ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can manage own sessions" ON public.user_sessions
  FOR ALL USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

-- =============================================
-- 10. INDEXES
-- =============================================
CREATE INDEX idx_users_username ON public.users(username);
CREATE INDEX idx_users_created_at ON public.users(created_at);

CREATE INDEX idx_login_history_user ON public.user_login_history(user_id);
CREATE INDEX idx_login_history_timestamp ON public.user_login_history(attempted_at DESC);

CREATE INDEX idx_signup_history_user ON public.user_signup_history(user_id);
CREATE INDEX idx_signup_history_timestamp ON public.user_signup_history(signed_up_at DESC);

CREATE INDEX idx_emergency_contacts_user ON public.emergency_contacts(user_id);
CREATE INDEX idx_emergency_contacts_primary ON public.emergency_contacts(user_id, is_primary);

CREATE INDEX idx_check_ins_user ON public.check_ins(user_id);
CREATE INDEX idx_check_ins_status ON public.check_ins(user_id, status);
CREATE INDEX idx_check_ins_expires ON public.check_ins(expires_at);

CREATE INDEX idx_emergency_events_user ON public.emergency_events(user_id);
CREATE INDEX idx_emergency_events_type ON public.emergency_events(user_id, event_type);
CREATE INDEX idx_emergency_events_created ON public.emergency_events(created_at DESC);

CREATE INDEX idx_user_sessions_user ON public.user_sessions(user_id);

-- =============================================
-- 11. TRIGGERS FOR TIMESTAMPS & AUTO PROFILE SYNC
-- =============================================
CREATE OR REPLACE FUNCTION public.handle_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trigger_updated_at_users
  BEFORE UPDATE ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

CREATE TRIGGER trigger_updated_at_contacts
  BEFORE UPDATE ON public.emergency_contacts
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

CREATE TRIGGER trigger_updated_at_check_ins
  BEFORE UPDATE ON public.check_ins
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

CREATE TRIGGER trigger_updated_at_emergency_events
  BEFORE UPDATE ON public.emergency_events
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

-- Automatically create public.users row when a user signs up via Supabase Auth
CREATE OR REPLACE FUNCTION public.handle_new_auth_user()
RETURNS TRIGGER AS $$
DECLARE
  base_username TEXT;
  final_username TEXT;
BEGIN
  base_username := COALESCE(
    NULLIF(TRIM(NEW.raw_user_meta_data->>'username'), ''),
    SPLIT_PART(NEW.email, '@', 1),
    'user'
  );
  final_username := base_username;

  IF EXISTS (SELECT 1 FROM public.users WHERE username = final_username) THEN
    final_username := base_username || '_' || SUBSTR(NEW.id::TEXT, 1, 6);
  END IF;

  INSERT INTO public.users (id, full_name, username, email_verified)
  VALUES (
    NEW.id,
    COALESCE(NULLIF(TRIM(NEW.raw_user_meta_data->>'full_name'), ''), final_username),
    final_username,
    NEW.email_confirmed_at IS NOT NULL
  )
  ON CONFLICT (id) DO NOTHING;

  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_auth_user();

-- =============================================
-- 12. WHERE PASSWORDS LIVE (READ THIS FIRST)
-- =============================================
-- IMPORTANT: Supabase Auth (GoTrue) stores the bcrypt password hash in
--   auth.users.encrypted_password
-- public.users has NO password/hash column at all - it only holds the profile.
--
-- The Flutter app never hashes or stores passwords itself:
--   * signUp()           -> supabase.auth.signUp(email, password, ...)  (GoTrue hashes)
--   * signIn()           -> supabase.auth.signInWithPassword(email, password) (GoTrue verifies)
--   * resetPassword()    -> supabase.auth.resetPasswordForEmail(email)
--
-- Therefore "Invalid login credentials" is always one of:
--   1. the auth.users row is unconfirmed (fixed in section 13),
--   2. the password does not match the stored hash (fixed in section 15), or
--   3. the email belongs to a different Supabase project than .env points to.
-- It is NEVER because of a public.users password column.

-- =============================================
-- 13. CONFIRM UNVERIFIED ACCOUNTS
-- Fixes "Email not confirmed" / "Please verify your email address".
-- (You can also disable "Confirm email" under
--  Authentication -> Providers -> Email in the Supabase Dashboard.)
-- =============================================
UPDATE auth.users
SET email_confirmed_at = COALESCE(email_confirmed_at, NOW())
WHERE email_confirmed_at IS NULL;

-- =============================================
-- 14. BACKFILL / SYNC MISSING public.users ROWS
-- Recreates profile rows for auth users created before this script ran.
-- =============================================
INSERT INTO public.users (id, full_name, username, email_verified)
SELECT
  au.id,
  COALESCE(NULLIF(TRIM(au.raw_user_meta_data->>'full_name'), ''), SPLIT_PART(au.email, '@', 1)),
  CASE
    WHEN ROW_NUMBER() OVER (PARTITION BY COALESCE(NULLIF(TRIM(au.raw_user_meta_data->>'username'), ''), SPLIT_PART(au.email, '@', 1)) ORDER BY au.created_at) = 1
      THEN COALESCE(NULLIF(TRIM(au.raw_user_meta_data->>'username'), ''), SPLIT_PART(au.email, '@', 1))
    ELSE COALESCE(NULLIF(TRIM(au.raw_user_meta_data->>'username'), ''), SPLIT_PART(au.email, '@', 1)) || '_' || SUBSTR(au.id::TEXT, 1, 6)
  END,
  TRUE
FROM auth.users au
ON CONFLICT (id) DO UPDATE SET
  email_verified = TRUE,
  full_name = COALESCE(users.full_name, EXCLUDED.full_name);

-- =============================================
-- 15. OPTIONAL SAFE HELPER: RESET A TEST USER'S PASSWORD HASH
-- =============================================
-- Use this ONLY when you are sure the email/password are correct but GoTrue
-- still returns "Invalid login credentials" (i.e. the stored hash was
-- overwritten/mismatched during an earlier test).
--
-- pgcrypto (enabled at the top of this file) provides crypt() and gen_salt().
-- bcrypt ('bf') is the same algorithm GoTrue uses, so the app's normal
-- signInWithPassword() will verify against this hash immediately.
--
-- 15a. Inspect recent auth users (safe, read-only):
-- SELECT id, email, email_confirmed_at,
--        (encrypted_password IS NOT NULL) AS has_password,
--        created_at, last_sign_in_at
-- FROM auth.users
-- ORDER BY created_at DESC
-- LIMIT 20;
--
-- 15b. Reset one test account. Replace BOTH literals, then run just this block:
--
-- UPDATE auth.users
-- SET
--   encrypted_password = crypt('YourNewPassword', gen_salt('bf')),
--   email_confirmed_at = COALESCE(email_confirmed_at, NOW()),
--   updated_at         = NOW(),
--   banned_until       = NULL,
--   deleted_at         = NULL
-- WHERE lower(email) = lower('test@example.com');
--
-- 15c. Verify the reset (optional):
-- SELECT email, email_confirmed_at,
--        (encrypted_password = crypt('YourNewPassword', encrypted_password)) AS password_matches
-- FROM auth.users
-- WHERE lower(email) = lower('test@example.com');

-- 16. DEMO / TEST MODE: allow demo location SMS events in emergency_events.
ALTER TABLE public.emergency_events
  DROP CONSTRAINT IF EXISTS emergency_events_event_type_check;
ALTER TABLE public.emergency_events
  ADD CONSTRAINT emergency_events_event_type_check
  CHECK (event_type IN ('sos', 'check_in', 'duress', 'demo_test'));
