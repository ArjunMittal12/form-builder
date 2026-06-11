-- =============================================================
--  Form Builder — DBS Lab Mini Project
--  Schema: tables, constraints, views, triggers, events, procs
-- =============================================================

DROP DATABASE IF EXISTS form_builder;
CREATE DATABASE form_builder;
USE form_builder;

SET GLOBAL event_scheduler = ON;

-- -------------------------------------------------------------
-- 1. USERS
-- -------------------------------------------------------------
CREATE TABLE users (
    user_id      INT AUTO_INCREMENT PRIMARY KEY,
    username     VARCHAR(50)  NOT NULL UNIQUE,
    password_sha CHAR(64)     NOT NULL,
    email        VARCHAR(120) NOT NULL UNIQUE,
    department   VARCHAR(20)  NOT NULL,
    year         INT          NOT NULL,
    age          INT          NOT NULL,
    role         ENUM('creator','respondent') NOT NULL DEFAULT 'respondent',
    created_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_user_age  CHECK (age  BETWEEN 10 AND 100),
    CONSTRAINT chk_user_year CHECK (year BETWEEN 1 AND 6)
) ENGINE=InnoDB;

-- -------------------------------------------------------------
-- 2. FORMS
-- -------------------------------------------------------------
CREATE TABLE forms (
    form_id              INT AUTO_INCREMENT PRIMARY KEY,
    creator_id           INT NOT NULL,
    title                VARCHAR(200) NOT NULL,
    description          TEXT,
    start_dt             DATETIME NOT NULL,
    end_dt               DATETIME NOT NULL,
    is_locked            TINYINT(1) NOT NULL DEFAULT 0,
    show_stats_realtime  TINYINT(1) NOT NULL DEFAULT 0,
    is_mandatory         TINYINT(1) NOT NULL DEFAULT 0,
    created_at           DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (creator_id) REFERENCES users(user_id) ON DELETE CASCADE,
    CONSTRAINT chk_form_dates CHECK (end_dt > start_dt)
) ENGINE=InnoDB;

-- -------------------------------------------------------------
-- 3. QUESTIONS  (EAV-style: one row per question definition)
-- -------------------------------------------------------------
CREATE TABLE questions (
    question_id   INT AUTO_INCREMENT PRIMARY KEY,
    form_id       INT NOT NULL,
    q_order       INT NOT NULL,
    q_text        VARCHAR(500) NOT NULL,
    q_type        ENUM('text','numeric','mcq','yesno') NOT NULL,
    is_required   TINYINT(1) NOT NULL DEFAULT 1,
    default_value VARCHAR(200),
    min_val       DECIMAL(15,4),  -- numeric range
    max_val       DECIMAL(15,4),
    min_len       INT,            -- text length
    max_len       INT,
    FOREIGN KEY (form_id) REFERENCES forms(form_id) ON DELETE CASCADE,
    CONSTRAINT chk_q_numeric_range CHECK (min_val IS NULL OR max_val IS NULL OR max_val >= min_val),
    CONSTRAINT chk_q_text_range    CHECK (min_len IS NULL OR max_len IS NULL OR max_len >= min_len)
) ENGINE=InnoDB;

-- -------------------------------------------------------------
-- 4. QUESTION OPTIONS  (only for MCQ)
-- -------------------------------------------------------------
CREATE TABLE question_options (
    option_id   INT AUTO_INCREMENT PRIMARY KEY,
    question_id INT NOT NULL,
    opt_order   INT NOT NULL,
    opt_text    VARCHAR(200) NOT NULL,
    FOREIGN KEY (question_id) REFERENCES questions(question_id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- -------------------------------------------------------------
-- 5. ELIGIBILITY PREDICATES  (REQ 2)
--    Multiple predicates for a form are AND-ed together.
-- -------------------------------------------------------------
CREATE TABLE eligibility_predicates (
    pred_id   INT AUTO_INCREMENT PRIMARY KEY,
    form_id   INT NOT NULL,
    attribute ENUM('department','year','age') NOT NULL,
    operator  ENUM('=','!=','>','<','>=','<=') NOT NULL,
    value     VARCHAR(50) NOT NULL,
    FOREIGN KEY (form_id) REFERENCES forms(form_id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- -------------------------------------------------------------
-- 6. RESPONSES  (one per user per form)
-- -------------------------------------------------------------
CREATE TABLE responses (
    response_id  INT AUTO_INCREMENT PRIMARY KEY,
    form_id      INT NOT NULL,
    user_id      INT NOT NULL,
    submitted_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY uniq_form_user (form_id, user_id),
    FOREIGN KEY (form_id) REFERENCES forms(form_id) ON DELETE CASCADE,
    FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- -------------------------------------------------------------
-- 7. ANSWERS  (EAV — variable types in one table)
-- -------------------------------------------------------------
CREATE TABLE answers (
    answer_id     INT AUTO_INCREMENT PRIMARY KEY,
    response_id   INT NOT NULL,
    question_id   INT NOT NULL,
    ans_text      VARCHAR(1000),
    ans_numeric   DECIMAL(15,4),
    ans_option_id INT,
    FOREIGN KEY (response_id)   REFERENCES responses(response_id)        ON DELETE CASCADE,
    FOREIGN KEY (question_id)   REFERENCES questions(question_id)        ON DELETE CASCADE,
    FOREIGN KEY (ans_option_id) REFERENCES question_options(option_id)   ON DELETE SET NULL
) ENGINE=InnoDB;

-- -------------------------------------------------------------
-- 8. MANDATORY RECIPIENTS  (for REQ 6 non-responder detection)
-- -------------------------------------------------------------
CREATE TABLE mandatory_recipients (
    form_id INT NOT NULL,
    user_id INT NOT NULL,
    PRIMARY KEY (form_id, user_id),
    FOREIGN KEY (form_id) REFERENCES forms(form_id) ON DELETE CASCADE,
    FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- =============================================================
--  TRIGGERS
-- =============================================================

DELIMITER $$

-- REQ 3: reject submissions if form is locked or past deadline ----
CREATE TRIGGER trg_response_before_insert
BEFORE INSERT ON responses
FOR EACH ROW
BEGIN
    DECLARE v_locked TINYINT(1);
    DECLARE v_end    DATETIME;
    SELECT is_locked, end_dt INTO v_locked, v_end
      FROM forms WHERE form_id = NEW.form_id;

    IF v_locked = 1 OR NOW() > v_end THEN
        SIGNAL SQLSTATE '45000'
          SET MESSAGE_TEXT = 'Form is locked or past its deadline.';
    END IF;
END$$

-- REQ 4: validate every answer against the question's constraints --
CREATE TRIGGER trg_answer_before_insert
BEFORE INSERT ON answers
FOR EACH ROW
BEGIN
    DECLARE v_type    ENUM('text','numeric','mcq','yesno');
    DECLARE v_min     DECIMAL(15,4);
    DECLARE v_max     DECIMAL(15,4);
    DECLARE v_min_len INT;
    DECLARE v_max_len INT;
    DECLARE v_required TINYINT(1);

    SELECT q_type, min_val, max_val, min_len, max_len, is_required
      INTO v_type, v_min, v_max, v_min_len, v_max_len, v_required
      FROM questions WHERE question_id = NEW.question_id;

    IF v_type = 'numeric' THEN
        IF NEW.ans_numeric IS NULL AND v_required = 1 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Numeric answer required.';
        END IF;
        IF v_min IS NOT NULL AND NEW.ans_numeric < v_min THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Numeric answer below minimum.';
        END IF;
        IF v_max IS NOT NULL AND NEW.ans_numeric > v_max THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Numeric answer above maximum.';
        END IF;

    ELSEIF v_type = 'text' THEN
        IF (NEW.ans_text IS NULL OR NEW.ans_text = '') AND v_required = 1 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Text answer required.';
        END IF;
        IF v_min_len IS NOT NULL AND CHAR_LENGTH(NEW.ans_text) < v_min_len THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Text answer too short.';
        END IF;
        IF v_max_len IS NOT NULL AND CHAR_LENGTH(NEW.ans_text) > v_max_len THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Text answer too long.';
        END IF;

    ELSEIF v_type = 'mcq' THEN
        IF NEW.ans_option_id IS NULL AND v_required = 1 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Option selection required.';
        END IF;

    ELSEIF v_type = 'yesno' THEN
        IF NEW.ans_text NOT IN ('Yes','No') THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Yes/No answer must be Yes or No.';
        END IF;
    END IF;
END$$

DELIMITER ;

-- =============================================================
--  EVENT — auto-lock expired forms every minute (REQ 3)
-- =============================================================
DROP EVENT IF EXISTS ev_lock_expired_forms;
CREATE EVENT ev_lock_expired_forms
ON SCHEDULE EVERY 1 MINUTE
DO
    UPDATE forms SET is_locked = 1
     WHERE is_locked = 0 AND end_dt < NOW();

-- =============================================================
--  STORED PROCEDURE — eligibility check (REQ 2)
--  Evaluates all eligibility_predicates of a form against a user.
-- =============================================================
DELIMITER $$

DROP PROCEDURE IF EXISTS sp_check_eligibility$$
CREATE PROCEDURE sp_check_eligibility(IN p_user_id INT, IN p_form_id INT, OUT p_eligible TINYINT)
BEGIN
    DECLARE v_fail INT DEFAULT 0;

    SELECT COUNT(*) INTO v_fail
      FROM eligibility_predicates ep
      JOIN users u ON u.user_id = p_user_id
     WHERE ep.form_id = p_form_id
       AND NOT (
            (ep.attribute = 'department' AND (
                 (ep.operator = '='  AND u.department  = ep.value) OR
                 (ep.operator = '!=' AND u.department <> ep.value)
            ))
         OR (ep.attribute = 'year' AND (
                 (ep.operator = '='  AND u.year =  CAST(ep.value AS UNSIGNED)) OR
                 (ep.operator = '!=' AND u.year <> CAST(ep.value AS UNSIGNED)) OR
                 (ep.operator = '>'  AND u.year >  CAST(ep.value AS UNSIGNED)) OR
                 (ep.operator = '<'  AND u.year <  CAST(ep.value AS UNSIGNED)) OR
                 (ep.operator = '>=' AND u.year >= CAST(ep.value AS UNSIGNED)) OR
                 (ep.operator = '<=' AND u.year <= CAST(ep.value AS UNSIGNED))
            ))
         OR (ep.attribute = 'age' AND (
                 (ep.operator = '='  AND u.age =  CAST(ep.value AS UNSIGNED)) OR
                 (ep.operator = '!=' AND u.age <> CAST(ep.value AS UNSIGNED)) OR
                 (ep.operator = '>'  AND u.age >  CAST(ep.value AS UNSIGNED)) OR
                 (ep.operator = '<'  AND u.age <  CAST(ep.value AS UNSIGNED)) OR
                 (ep.operator = '>=' AND u.age >= CAST(ep.value AS UNSIGNED)) OR
                 (ep.operator = '<=' AND u.age <= CAST(ep.value AS UNSIGNED))
            ))
       );

    SET p_eligible = IF(v_fail = 0, 1, 0);
END$$

DELIMITER ;

-- =============================================================
--  VIEWS — aggregate statistics (REQ 5) and non-responders (REQ 6)
-- =============================================================

-- Numeric stats: avg / min / max / count per numeric question
CREATE OR REPLACE VIEW v_stats_numeric AS
SELECT q.form_id,
       q.question_id,
       q.q_text,
       COUNT(a.ans_numeric)            AS response_count,
       ROUND(AVG(a.ans_numeric), 2)    AS avg_value,
       MIN(a.ans_numeric)              AS min_value,
       MAX(a.ans_numeric)              AS max_value
  FROM questions q
  LEFT JOIN answers a ON a.question_id = q.question_id
 WHERE q.q_type = 'numeric'
 GROUP BY q.form_id, q.question_id, q.q_text;

-- MCQ stats: count per option
CREATE OR REPLACE VIEW v_stats_mcq AS
SELECT q.form_id,
       q.question_id,
       q.q_text,
       o.option_id,
       o.opt_text,
       COUNT(a.answer_id) AS vote_count
  FROM questions q
  JOIN question_options o ON o.question_id = q.question_id
  LEFT JOIN answers a     ON a.ans_option_id = o.option_id
 WHERE q.q_type = 'mcq'
 GROUP BY q.form_id, q.question_id, q.q_text, o.option_id, o.opt_text;

-- Yes/No stats
CREATE OR REPLACE VIEW v_stats_yesno AS
SELECT q.form_id,
       q.question_id,
       q.q_text,
       SUM(CASE WHEN a.ans_text = 'Yes' THEN 1 ELSE 0 END) AS yes_count,
       SUM(CASE WHEN a.ans_text = 'No'  THEN 1 ELSE 0 END) AS no_count
  FROM questions q
  LEFT JOIN answers a ON a.question_id = q.question_id
 WHERE q.q_type = 'yesno'
 GROUP BY q.form_id, q.question_id, q.q_text;

-- REQ 6: pending submissions for mandatory forms (NOT EXISTS)
CREATE OR REPLACE VIEW v_non_responders AS
SELECT f.form_id,
       f.title       AS form_title,
       u.user_id,
       u.username,
       u.email
  FROM forms f
  JOIN mandatory_recipients mr ON mr.form_id = f.form_id
  JOIN users u                 ON u.user_id  = mr.user_id
 WHERE f.is_mandatory = 1
   AND NOT EXISTS (
         SELECT 1 FROM responses r
          WHERE r.form_id = f.form_id
            AND r.user_id = u.user_id
       );
