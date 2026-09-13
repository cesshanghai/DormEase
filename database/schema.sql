-- ============================================================
-- DormEase Database Schema
-- Based on the finalized ERD. Run this against a MySQL 8+ instance.
-- ============================================================

CREATE DATABASE IF NOT EXISTS dormease;
USE dormease;

-- ------------------------------------------------------------
-- USERS
-- Covers Administrator, Staff, and Resident accounts.
-- Admin creates all accounts (no self-registration).
-- ------------------------------------------------------------
CREATE TABLE users (
    user_id          INT AUTO_INCREMENT PRIMARY KEY,
    username         VARCHAR(50)  NOT NULL UNIQUE,
    password_hash    VARCHAR(255) NOT NULL,
    role             ENUM('Administrator', 'Staff', 'Resident') NOT NULL,
    position         ENUM('Front Desk', 'Caretaker', 'Maintenance') DEFAULT NULL, -- Staff only
    full_name        VARCHAR(150) NOT NULL,
    contact_number   VARCHAR(20),
    is_first_login   BOOLEAN NOT NULL DEFAULT TRUE, -- forces password change on first login
    status           ENUM('Active', 'Inactive') NOT NULL DEFAULT 'Active',
    created_at       DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- ------------------------------------------------------------
-- ROOMS
-- Identified by room_number ONLY - never floor/wing.
-- capacity = total bed spaces in the room.
-- ------------------------------------------------------------
CREATE TABLE rooms (
    room_id       INT AUTO_INCREMENT PRIMARY KEY,
    room_number   VARCHAR(20) NOT NULL UNIQUE,
    capacity      INT NOT NULL,           -- total bed spaces
    monthly_rate  DECIMAL(10,2) NOT NULL, -- per bed space
    status        ENUM('Occupied', 'Vacant') NOT NULL DEFAULT 'Vacant'
);

-- ------------------------------------------------------------
-- RESIDENT_PROFILES
-- Extends a USERS row (role=Resident) with dorm-specific info.
-- ------------------------------------------------------------
CREATE TABLE resident_profiles (
    resident_id        INT AUTO_INCREMENT PRIMARY KEY,
    user_id            INT NOT NULL UNIQUE,
    room_id            INT NOT NULL,
    bed_number         VARCHAR(10) NOT NULL, -- e.g. "Bed A", "Bed B"
    emergency_contact  VARCHAR(255),
    move_in_date       DATE,
    status             ENUM('Active', 'Inactive') NOT NULL DEFAULT 'Active',

    FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE,
    FOREIGN KEY (room_id) REFERENCES rooms(room_id) ON DELETE RESTRICT,
    UNIQUE KEY unique_bed_per_room (room_id, bed_number)
);

-- ------------------------------------------------------------
-- PAYMENTS
-- Supports two methods: GCash (needs verification) and Cash
-- (recorded directly by admin, already confirmed in person).
-- ------------------------------------------------------------
CREATE TABLE payments (
    payment_id                INT AUTO_INCREMENT PRIMARY KEY,
    resident_id                INT NOT NULL,
    amount                      DECIMAL(10,2) NOT NULL,
    due_date                    DATE NOT NULL,
    payment_date                DATE DEFAULT NULL,
    payment_method               ENUM('GCash', 'Cash') NOT NULL,
    status                       ENUM('Paid', 'Pending', 'Overdue') NOT NULL DEFAULT 'Pending',
    proof_image_url              VARCHAR(255) DEFAULT NULL, -- required for GCash, optional for Cash
    rejection_reason             VARCHAR(255) DEFAULT NULL,
    recorded_or_verified_by      INT DEFAULT NULL, -- FK to users (admin/staff)

    FOREIGN KEY (resident_id) REFERENCES resident_profiles(resident_id) ON DELETE CASCADE,
    FOREIGN KEY (recorded_or_verified_by) REFERENCES users(user_id) ON DELETE SET NULL
);

-- ------------------------------------------------------------
-- MAINTENANCE_REQUESTS
-- category = final/confirmed category.
-- ai_suggested_category = what the rule-based classifier suggested.
-- ------------------------------------------------------------
CREATE TABLE maintenance_requests (
    request_id            INT AUTO_INCREMENT PRIMARY KEY,
    resident_id            INT DEFAULT NULL, -- nullable: can be a staff-observed ticket
    room_id                INT NOT NULL,
    category                ENUM('Electrical', 'Plumbing', 'Furniture', 'Cleaning') NOT NULL,
    ai_suggested_category   ENUM('Electrical', 'Plumbing', 'Furniture', 'Cleaning') DEFAULT NULL,
    description             TEXT,
    photo_url               VARCHAR(255),
    priority                ENUM('Urgent', 'Routine') NOT NULL DEFAULT 'Routine',
    status                  ENUM('New', 'In Progress', 'Resolved') NOT NULL DEFAULT 'New',
    assigned_to             INT DEFAULT NULL, -- FK to users (Staff)
    created_at              DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    resolved_at              DATETIME DEFAULT NULL,

    FOREIGN KEY (resident_id) REFERENCES resident_profiles(resident_id) ON DELETE SET NULL,
    FOREIGN KEY (room_id) REFERENCES rooms(room_id) ON DELETE CASCADE,
    FOREIGN KEY (assigned_to) REFERENCES users(user_id) ON DELETE SET NULL
);

-- ------------------------------------------------------------
-- ANNOUNCEMENTS
-- Posted by Admin, visible to Residents and Guests (read-only).
-- ------------------------------------------------------------
CREATE TABLE announcements (
    announcement_id  INT AUTO_INCREMENT PRIMARY KEY,
    title            VARCHAR(200) NOT NULL,
    message          TEXT NOT NULL,
    posted_by        INT NOT NULL, -- FK to users (Admin)
    posted_at        DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,

    FOREIGN KEY (posted_by) REFERENCES users(user_id) ON DELETE CASCADE
);

-- ============================================================
-- Notes:
-- - "is_first_login" on users drives the forced First-Login/
--   Set Password redirect described in docs/BLUEPRINT.md.
-- - There is no email system in DormEase by design - login is
--   by username only. Do not add an email column unless the
--   group deliberately decides to support email-based login.
-- - Rule-based category matching (ai_suggested_category) is
--   application logic, not a database feature - implement the
--   keyword-matching function in your backend code.
-- ============================================================
