-- =============================================================
--  Seed data for demo
--  Passwords are SHA-256 of the plain text shown in comments.
-- =============================================================
USE form_builder;

-- password = "pass123"  -> SHA2('pass123', 256)
INSERT INTO users (username, password_sha, email, department, year, age, role) VALUES
('alice',   SHA2('pass123', 256), 'alice@uni.edu',   'CSE', 3, 21, 'creator'),
('bob',     SHA2('pass123', 256), 'bob@uni.edu',     'CSE', 3, 20, 'respondent'),
('charlie', SHA2('pass123', 256), 'charlie@uni.edu', 'CSE', 2, 19, 'respondent'),
('diana',   SHA2('pass123', 256), 'diana@uni.edu',   'ECE', 3, 21, 'respondent'),
('eve',     SHA2('pass123', 256), 'eve@uni.edu',     'CSE', 3, 22, 'respondent');

-- A sample form by Alice ----------------------------------------
INSERT INTO forms (creator_id, title, description, start_dt, end_dt,
                   show_stats_realtime, is_mandatory)
VALUES (1,
        'CSE 3rd Year Feedback Survey',
        'Mandatory feedback for CSE 3rd-year students.',
        NOW() - INTERVAL 1 DAY,
        NOW() + INTERVAL 7 DAY,
        1, 1);

-- Eligibility: department='CSE' AND year=3 ----------------------
INSERT INTO eligibility_predicates (form_id, attribute, operator, value) VALUES
(1, 'department', '=', 'CSE'),
(1, 'year',       '=', '3');

-- Questions ------------------------------------------------------
INSERT INTO questions (form_id, q_order, q_text, q_type, is_required, min_val, max_val, min_len, max_len) VALUES
(1, 1, 'Rate the DBS lab (1 to 10)',         'numeric', 1, 1, 10,   NULL, NULL),
(1, 2, 'Which topic was most useful?',       'mcq',     1, NULL, NULL, NULL, NULL),
(1, 3, 'Would you recommend the course?',    'yesno',   1, NULL, NULL, NULL, NULL),
(1, 4, 'Any additional comments?',           'text',    0, NULL, NULL, 0, 500);

INSERT INTO question_options (question_id, opt_order, opt_text) VALUES
(2, 1, 'SQL queries'),
(2, 2, 'Triggers and procedures'),
(2, 3, 'Normalization'),
(2, 4, 'Transactions');

-- Mandatory recipients = all CSE year-3 users -------------------
INSERT INTO mandatory_recipients (form_id, user_id)
SELECT 1, user_id FROM users WHERE department = 'CSE' AND year = 3;
