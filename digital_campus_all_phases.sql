-- DIGITAL CAMPUS GUIDE - COMPLETE DATABASE SCRIPT (PHASES 1-4)
-- Target: MySQL 8.0.16 or later.
-- Phase 1: project requirements and business rules (documented in comments/schema).
-- Phase 2: relational design and entity relationships.
-- Phase 3: normalized schema, constraints, sample data, and verification queries.
-- Phase 4: cursor programs, procedures, functions, triggers, and demo calls.
--
-- The PDF describes Phases 1-2 as analysis/design and gives Phase 3 PostgreSQL SQL.
-- This script ports the documented database design and Phase 4 programs to MySQL 8.
-- Run on a demo database. It does not DROP existing tables. The sample password hashes
-- below are placeholders only; replace them with securely generated application hashes.

CREATE DATABASE IF NOT EXISTS digital_campus
  CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE digital_campus;

-- Remove project triggers before reseeding, so rerunning the demo does not run
-- workflow/audit rules against the sample rows while they are being refreshed.
DROP TRIGGER IF EXISTS trg_staff_location_bi;
DROP TRIGGER IF EXISTS trg_staff_location_bu;
DROP TRIGGER IF EXISTS trg_app_user_bu;
DROP TRIGGER IF EXISTS trg_admin_log_bi;
DROP TRIGGER IF EXISTS trg_correction_workflow_bu;
DROP TRIGGER IF EXISTS trg_correction_audit_au;

-- -----------------------------------------------------------------------------
-- PHASES 2-3: normalized relational schema
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS building (
  building_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  building_name VARCHAR(160) NOT NULL UNIQUE,
  building_code VARCHAR(30) UNIQUE,
  number_of_floors SMALLINT NOT NULL CHECK (number_of_floors >= 0),
  latitude DECIMAL(9,6) NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude DECIMAL(9,6) NULL CHECK (longitude BETWEEN -180 AND 180)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS location (
  location_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  building_id BIGINT UNSIGNED NOT NULL,
  location_name VARCHAR(180) NOT NULL,
  floor_number SMALLINT NULL,
  room_number VARCHAR(40) NULL,
  description TEXT NULL,
  status VARCHAR(24) NOT NULL DEFAULT 'Active',
  CONSTRAINT chk_location_status CHECK (status IN ('Active','Temporarily Closed','Under Renovation')),
  CONSTRAINT fk_location_building FOREIGN KEY (building_id) REFERENCES building(building_id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS category (
  category_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  category_name VARCHAR(100) NOT NULL UNIQUE,
  icon_reference VARCHAR(255) NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS location_category (
  location_category_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  location_id BIGINT UNSIGNED NOT NULL,
  category_id BIGINT UNSIGNED NOT NULL,
  is_primary_category BOOLEAN NOT NULL DEFAULT FALSE,
  primary_location_id BIGINT UNSIGNED GENERATED ALWAYS AS
    (CASE WHEN is_primary_category THEN location_id ELSE NULL END) STORED,
  UNIQUE KEY uq_location_category (location_id, category_id),
  UNIQUE KEY uq_one_primary_category (primary_location_id),
  CONSTRAINT fk_location_category_location FOREIGN KEY (location_id) REFERENCES location(location_id) ON DELETE CASCADE,
  CONSTRAINT fk_location_category_category FOREIGN KEY (category_id) REFERENCES category(category_id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS operating_hours (
  hours_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  location_id BIGINT UNSIGNED NOT NULL,
  day_of_week TINYINT UNSIGNED NOT NULL,
  opening_time TIME NULL,
  closing_time TIME NULL,
  is_closed_all_day BOOLEAN NOT NULL DEFAULT FALSE,
  UNIQUE KEY uq_location_day (location_id, day_of_week),
  CONSTRAINT chk_day_of_week CHECK (day_of_week BETWEEN 1 AND 7),
  CONSTRAINT chk_operating_hours CHECK (
    (is_closed_all_day AND opening_time IS NULL AND closing_time IS NULL) OR
    (NOT is_closed_all_day AND opening_time IS NOT NULL AND closing_time IS NOT NULL AND opening_time < closing_time)
  ),
  CONSTRAINT fk_hours_location FOREIGN KEY (location_id) REFERENCES location(location_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS starting_point (
  starting_point_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  point_name VARCHAR(120) NOT NULL UNIQUE,
  latitude DECIMAL(9,6) NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude DECIMAL(9,6) NOT NULL CHECK (longitude BETWEEN -180 AND 180)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS route_estimate (
  estimate_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  starting_point_id BIGINT UNSIGNED NOT NULL,
  location_id BIGINT UNSIGNED NOT NULL,
  distance_meters INT UNSIGNED NOT NULL,
  estimated_walk_minutes INT UNSIGNED NOT NULL,
  last_calculated_date DATE NOT NULL,
  UNIQUE KEY uq_route_pair (starting_point_id, location_id),
  CONSTRAINT fk_route_start FOREIGN KEY (starting_point_id) REFERENCES starting_point(starting_point_id) ON DELETE CASCADE,
  CONSTRAINT fk_route_location FOREIGN KEY (location_id) REFERENCES location(location_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS app_user (
  user_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  full_name VARCHAR(160) NOT NULL,
  email VARCHAR(254) NOT NULL UNIQUE,
  password_hash VARCHAR(255) NOT NULL,
  role VARCHAR(10) NOT NULL,
  date_joined DATE NOT NULL DEFAULT (CURRENT_DATE),
  CONSTRAINT chk_user_role CHECK (role IN ('Staff','Admin'))
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS staff_location (
  staff_location_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  user_id BIGINT UNSIGNED NOT NULL,
  location_id BIGINT UNSIGNED NOT NULL,
  designation VARCHAR(120) NOT NULL,
  UNIQUE KEY uq_staff_location (user_id, location_id),
  CONSTRAINT fk_staff_user FOREIGN KEY (user_id) REFERENCES app_user(user_id) ON DELETE CASCADE,
  CONSTRAINT fk_staff_location FOREIGN KEY (location_id) REFERENCES location(location_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS correction_request (
  request_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  issue_description TEXT NOT NULL,
  date_submitted DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  status VARCHAR(10) NOT NULL DEFAULT 'Pending',
  resolution_date DATETIME NULL,
  submitted_by_user_id BIGINT UNSIGNED NOT NULL,
  location_id BIGINT UNSIGNED NOT NULL,
  resolved_by_admin_user_id BIGINT UNSIGNED NULL,
  CONSTRAINT chk_correction_status CHECK (status IN ('Pending','Approved','Rejected')),
  CONSTRAINT chk_correction_resolution CHECK (
    (status = 'Pending' AND resolution_date IS NULL AND resolved_by_admin_user_id IS NULL) OR
    (status IN ('Approved','Rejected') AND resolution_date IS NOT NULL AND resolved_by_admin_user_id IS NOT NULL)
  ),
  CONSTRAINT fk_correction_submitter FOREIGN KEY (submitted_by_user_id) REFERENCES app_user(user_id),
  CONSTRAINT fk_correction_location FOREIGN KEY (location_id) REFERENCES location(location_id),
  CONSTRAINT fk_correction_resolver FOREIGN KEY (resolved_by_admin_user_id) REFERENCES app_user(user_id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS admin_log (
  log_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  action_type VARCHAR(32) NOT NULL,
  action_date DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  notes TEXT NULL,
  admin_user_id BIGINT UNSIGNED NOT NULL,
  building_id BIGINT UNSIGNED NULL,
  location_id BIGINT UNSIGNED NULL,
  request_id BIGINT UNSIGNED NULL,
  CONSTRAINT chk_admin_action CHECK (action_type IN ('Add Building','Add Location','Edit Location','Close Location','Resolve Correction Request')),
  CONSTRAINT chk_one_admin_target CHECK (
    (building_id IS NOT NULL) + (location_id IS NOT NULL) + (request_id IS NOT NULL) = 1
  ),
  CONSTRAINT chk_admin_action_target CHECK (
    (action_type = 'Add Building' AND building_id IS NOT NULL AND location_id IS NULL AND request_id IS NULL) OR
    (action_type IN ('Add Location','Edit Location','Close Location') AND location_id IS NOT NULL AND building_id IS NULL AND request_id IS NULL) OR
    (action_type = 'Resolve Correction Request' AND request_id IS NOT NULL AND building_id IS NULL AND location_id IS NULL)
  ),
  CONSTRAINT fk_admin_log_user FOREIGN KEY (admin_user_id) REFERENCES app_user(user_id),
  CONSTRAINT fk_admin_log_building FOREIGN KEY (building_id) REFERENCES building(building_id),
  CONSTRAINT fk_admin_log_location FOREIGN KEY (location_id) REFERENCES location(location_id),
  CONSTRAINT fk_admin_log_request FOREIGN KEY (request_id) REFERENCES correction_request(request_id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS search_log (
  search_log_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  search_term VARCHAR(300) NOT NULL,
  search_date DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  result_found BOOLEAN NOT NULL,
  location_id BIGINT UNSIGNED NULL,
  CONSTRAINT chk_search_result CHECK (
    (result_found AND location_id IS NOT NULL) OR (NOT result_found AND location_id IS NULL)
  ),
  CONSTRAINT fk_search_location FOREIGN KEY (location_id) REFERENCES location(location_id)
) ENGINE=InnoDB;

-- Phase 4 queue tables support repeatable route and correction review worklists.
CREATE TABLE IF NOT EXISTS route_review_queue (
  estimate_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
  queued_at DATETIME NOT NULL,
  age_days INT NOT NULL,
  CONSTRAINT fk_route_queue_estimate FOREIGN KEY (estimate_id) REFERENCES route_estimate(estimate_id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS correction_review_queue (
  request_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
  queued_at DATETIME NOT NULL,
  CONSTRAINT fk_correction_queue_request FOREIGN KEY (request_id) REFERENCES correction_request(request_id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- -----------------------------------------------------------------------------
-- PHASE 3: sample campus records (demo credentials are placeholders)
-- -----------------------------------------------------------------------------
INSERT INTO building (building_id, building_name, building_code, number_of_floors, latitude, longitude)
VALUES (1,'Central Learning Centre','CLC',4,27.717200,85.324000)
ON DUPLICATE KEY UPDATE building_name=VALUES(building_name);

INSERT INTO location (location_id, building_id, location_name, floor_number, room_number, description, status)
VALUES
  (1,1,'Library',1,'101','Main campus library','Active'),
  (2,1,'Admissions Office',0,'G02','Student admissions help desk','Active')
ON DUPLICATE KEY UPDATE location_name=VALUES(location_name), status=VALUES(status);

INSERT INTO category (category_id, category_name, icon_reference)
VALUES (1,'Academic','book'),(2,'Student Services','people'),(3,'Facilities','building')
ON DUPLICATE KEY UPDATE icon_reference=VALUES(icon_reference);

INSERT INTO location_category (location_category_id, location_id, category_id, is_primary_category)
VALUES (1,1,1,TRUE),(2,1,2,FALSE),(3,2,2,TRUE)
ON DUPLICATE KEY UPDATE is_primary_category=VALUES(is_primary_category);

INSERT INTO operating_hours (hours_id, location_id, day_of_week, opening_time, closing_time, is_closed_all_day)
VALUES
  (1,1,1,'08:00','17:00',FALSE),(2,1,2,'08:00','17:00',FALSE),
  (3,1,3,'08:00','17:00',FALSE),(4,1,4,'08:00','17:00',FALSE),
  (5,1,5,'08:00','17:00',FALSE),(6,1,6,'08:00','17:00',FALSE),
  (7,1,7,NULL,NULL,TRUE)
ON DUPLICATE KEY UPDATE opening_time=VALUES(opening_time), closing_time=VALUES(closing_time), is_closed_all_day=VALUES(is_closed_all_day);

INSERT INTO starting_point (starting_point_id, point_name, latitude, longitude)
VALUES (1,'Main Gate',27.716800,85.323500)
ON DUPLICATE KEY UPDATE point_name=VALUES(point_name);

INSERT INTO route_estimate (estimate_id, starting_point_id, location_id, distance_meters, estimated_walk_minutes, last_calculated_date)
VALUES (1,1,1,240,4,CURRENT_DATE - INTERVAL 120 DAY)
ON DUPLICATE KEY UPDATE last_calculated_date=VALUES(last_calculated_date);

INSERT INTO app_user (user_id, full_name, email, password_hash, role)
VALUES
  (1,'Asha Sharma','asha.staff@example.edu','$2b$example-staff-hash','Staff'),
  (2,'Ravi Karki','ravi.admin@example.edu','$2b$example-admin-hash','Admin')
ON DUPLICATE KEY UPDATE full_name=VALUES(full_name), role=VALUES(role);

INSERT INTO staff_location (staff_location_id, user_id, location_id, designation)
VALUES (1,1,1,'Librarian')
ON DUPLICATE KEY UPDATE designation=VALUES(designation);

-- A pending request is used by the Phase 4 queue and resolution demonstration.
INSERT INTO correction_request (request_id, issue_description, submitted_by_user_id, location_id)
VALUES (1,'Library room number is outdated',1,1)
ON DUPLICATE KEY UPDATE issue_description=VALUES(issue_description);

INSERT INTO search_log (search_log_id, search_term, result_found, location_id)
VALUES (1,'library',TRUE,1),(2,'cafeteria',FALSE,NULL)
ON DUPLICATE KEY UPDATE search_term=VALUES(search_term), result_found=VALUES(result_found), location_id=VALUES(location_id);

-- -----------------------------------------------------------------------------
-- PHASE 3: role and audit guard triggers
-- -----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_staff_location_bi;
DROP TRIGGER IF EXISTS trg_staff_location_bu;
DROP TRIGGER IF EXISTS trg_app_user_bu;
DROP TRIGGER IF EXISTS trg_admin_log_bi;
DELIMITER $$
CREATE TRIGGER trg_staff_location_bi BEFORE INSERT ON staff_location FOR EACH ROW
BEGIN
  DECLARE v_role VARCHAR(10);
  SELECT role INTO v_role FROM app_user WHERE user_id=NEW.user_id;
  IF v_role IS NULL OR v_role <> 'Staff' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Only Staff users may be assigned to locations';
  END IF;
END$$
CREATE TRIGGER trg_staff_location_bu BEFORE UPDATE ON staff_location FOR EACH ROW
BEGIN
  DECLARE v_role VARCHAR(10);
  SELECT role INTO v_role FROM app_user WHERE user_id=NEW.user_id;
  IF v_role IS NULL OR v_role <> 'Staff' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Only Staff users may be assigned to locations';
  END IF;
END$$
CREATE TRIGGER trg_app_user_bu BEFORE UPDATE ON app_user FOR EACH ROW
BEGIN
  IF NEW.role <> 'Staff' AND EXISTS (SELECT 1 FROM staff_location WHERE user_id=OLD.user_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='A user assigned to locations must remain Staff';
  END IF;
END$$
CREATE TRIGGER trg_admin_log_bi BEFORE INSERT ON admin_log FOR EACH ROW
BEGIN
  DECLARE v_role VARCHAR(10);
  SELECT role INTO v_role FROM app_user WHERE user_id=NEW.admin_user_id;
  IF v_role IS NULL OR v_role <> 'Admin' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Only an Admin may create an audit log entry';
  END IF;
END$$
DELIMITER ;

-- Seed an audit record for the existing sample change; use only if absent.
INSERT INTO admin_log (action_type, notes, admin_user_id, request_id)
SELECT 'Resolve Correction Request','Approved room number correction',2,1
WHERE NOT EXISTS (
  SELECT 1 FROM admin_log WHERE action_type='Resolve Correction Request' AND request_id=1
);

-- -----------------------------------------------------------------------------
-- PHASE 4: reusable MySQL stored programs
-- -----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_queue_stale_routes;
DROP PROCEDURE IF EXISTS sp_queue_pending_corrections;
DROP PROCEDURE IF EXISTS sp_submit_correction;
DROP PROCEDURE IF EXISTS sp_resolve_correction;
DROP FUNCTION IF EXISTS fn_walk_minutes;
DROP FUNCTION IF EXISTS fn_route_is_stale;
DROP TRIGGER IF EXISTS trg_correction_workflow_bu;
DROP TRIGGER IF EXISTS trg_correction_audit_au;
DELIMITER $$
CREATE PROCEDURE sp_queue_stale_routes(IN p_cutoff_days INT, OUT p_queued INT)
BEGIN
  DECLARE v_done BOOLEAN DEFAULT FALSE;
  DECLARE v_estimate_id BIGINT UNSIGNED;
  DECLARE v_age_days INT;
  DECLARE cur_routes CURSOR FOR
    SELECT estimate_id,DATEDIFF(CURRENT_DATE,last_calculated_date)
    FROM route_estimate WHERE DATEDIFF(CURRENT_DATE,last_calculated_date) > p_cutoff_days
    ORDER BY estimate_id;
  DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done=TRUE;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN ROLLBACK; RESIGNAL; END;
  IF p_cutoff_days IS NULL OR p_cutoff_days < 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Route age cutoff must be zero or greater';
  END IF;
  SET p_queued=0;
  START TRANSACTION;
  OPEN cur_routes;
  route_loop: LOOP
    FETCH cur_routes INTO v_estimate_id,v_age_days;
    IF v_done THEN LEAVE route_loop; END IF;
    INSERT INTO route_review_queue(estimate_id,queued_at,age_days)
    VALUES(v_estimate_id,CURRENT_TIMESTAMP,v_age_days)
    ON DUPLICATE KEY UPDATE queued_at=VALUES(queued_at),age_days=VALUES(age_days);
    SET p_queued=p_queued+1;
  END LOOP;
  CLOSE cur_routes;
  COMMIT;
END$$

CREATE PROCEDURE sp_queue_pending_corrections(OUT p_queued INT)
BEGIN
  DECLARE v_done BOOLEAN DEFAULT FALSE;
  DECLARE v_request_id BIGINT UNSIGNED;
  DECLARE cur_requests CURSOR FOR
    SELECT request_id FROM correction_request WHERE status='Pending' ORDER BY date_submitted,request_id;
  DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done=TRUE;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN ROLLBACK; RESIGNAL; END;
  SET p_queued=0;
  START TRANSACTION;
  OPEN cur_requests;
  request_loop: LOOP
    FETCH cur_requests INTO v_request_id;
    IF v_done THEN LEAVE request_loop; END IF;
    INSERT INTO correction_review_queue(request_id,queued_at)
    VALUES(v_request_id,CURRENT_TIMESTAMP)
    ON DUPLICATE KEY UPDATE queued_at=VALUES(queued_at);
    SET p_queued=p_queued+1;
  END LOOP;
  CLOSE cur_requests;
  COMMIT;
END$$

CREATE PROCEDURE sp_submit_correction(
  IN p_submitter_id BIGINT UNSIGNED, IN p_location_id BIGINT UNSIGNED,
  IN p_issue TEXT, OUT p_request_id BIGINT UNSIGNED)
BEGIN
  DECLARE v_role VARCHAR(10) DEFAULT NULL;
  DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_role=NULL;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN ROLLBACK; RESIGNAL; END;
  IF p_issue IS NULL OR CHAR_LENGTH(TRIM(p_issue))=0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Issue description cannot be empty';
  END IF;
  SELECT role INTO v_role FROM app_user WHERE user_id=p_submitter_id;
  IF v_role IS NULL OR v_role NOT IN ('Staff','Admin') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Submitter does not exist';
  END IF;
  START TRANSACTION;
  INSERT INTO correction_request(issue_description,submitted_by_user_id,location_id)
  VALUES(TRIM(p_issue),p_submitter_id,p_location_id);
  SET p_request_id=LAST_INSERT_ID();
  COMMIT;
END$$

CREATE PROCEDURE sp_resolve_correction(
  IN p_request_id BIGINT UNSIGNED, IN p_admin_id BIGINT UNSIGNED,
  IN p_decision VARCHAR(10), IN p_notes TEXT)
BEGIN
  DECLARE v_status VARCHAR(10) DEFAULT NULL;
  DECLARE v_role VARCHAR(10) DEFAULT NULL;
  DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_role=NULL;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN ROLLBACK; RESIGNAL; END;
  IF p_decision NOT IN ('Approved','Rejected') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Decision must be Approved or Rejected';
  END IF;
  SELECT role INTO v_role FROM app_user WHERE user_id=p_admin_id;
  IF v_role IS NULL OR v_role <> 'Admin' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Resolver must be an Admin';
  END IF;
  START TRANSACTION;
  SELECT status INTO v_status FROM correction_request WHERE request_id=p_request_id FOR UPDATE;
  IF v_status IS NULL OR v_status <> 'Pending' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Request does not exist or has already been decided';
  END IF;
  UPDATE correction_request
  SET status=p_decision,resolved_by_admin_user_id=p_admin_id,resolution_date=CURRENT_TIMESTAMP
  WHERE request_id=p_request_id;
  UPDATE admin_log SET notes=COALESCE(p_notes,notes)
  WHERE request_id=p_request_id AND action_type='Resolve Correction Request'
  ORDER BY log_id DESC LIMIT 1;
  COMMIT;
END$$

CREATE FUNCTION fn_walk_minutes(p_distance_m INT, p_speed_m_per_min DECIMAL(8,2))
RETURNS INT DETERMINISTIC NO SQL
BEGIN
  IF p_distance_m IS NULL OR p_distance_m < 0 OR p_speed_m_per_min IS NULL OR p_speed_m_per_min <= 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Distance must be nonnegative and walking speed must be positive';
  END IF;
  RETURN CEIL(p_distance_m / p_speed_m_per_min);
END$$

CREATE FUNCTION fn_route_is_stale(p_calculated DATE,p_as_of DATE,p_cutoff_days INT)
RETURNS BOOLEAN DETERMINISTIC NO SQL
BEGIN
  IF p_calculated IS NULL OR p_as_of IS NULL OR p_cutoff_days IS NULL OR p_cutoff_days < 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Dates are required and the cutoff cannot be negative';
  END IF;
  RETURN DATEDIFF(p_as_of,p_calculated) > p_cutoff_days;
END$$

CREATE TRIGGER trg_correction_workflow_bu
BEFORE UPDATE ON correction_request FOR EACH ROW
BEGIN
  DECLARE v_role VARCHAR(10) DEFAULT NULL;
  IF OLD.status <> 'Pending' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='A decided correction request cannot be changed';
  END IF;
  IF NEW.status NOT IN ('Approved','Rejected') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='A pending correction must be resolved as Approved or Rejected';
  END IF;
  IF NEW.resolved_by_admin_user_id IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='A resolver is required';
  END IF;
  SELECT role INTO v_role FROM app_user WHERE user_id=NEW.resolved_by_admin_user_id;
  IF v_role IS NULL OR v_role <> 'Admin' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Only an Admin can resolve a correction request';
  END IF;
  SET NEW.resolution_date=COALESCE(NEW.resolution_date,CURRENT_TIMESTAMP);
END$$

CREATE TRIGGER trg_correction_audit_au
AFTER UPDATE ON correction_request FOR EACH ROW
BEGIN
  INSERT INTO admin_log(action_type,notes,admin_user_id,request_id)
  VALUES ('Resolve Correction Request',
    CONCAT('Request ',NEW.request_id,' changed from ',OLD.status,' to ',NEW.status),
    NEW.resolved_by_admin_user_id,NEW.request_id);
END$$
DELIMITER ;

-- -----------------------------------------------------------------------------
-- PHASE 4: demonstration calls and Phase 3 verification queries
-- -----------------------------------------------------------------------------
SET @stale_routes = 0;
CALL sp_queue_stale_routes(90,@stale_routes);
SELECT @stale_routes AS stale_routes_queued;
SELECT * FROM route_review_queue;

SET @pending_corrections = 0;
CALL sp_queue_pending_corrections(@pending_corrections);
SELECT @pending_corrections AS pending_requests_queued;
SELECT * FROM correction_review_queue;

SET @new_request_id = NULL;
CALL sp_submit_correction(1,2,'Wayfinding sign near admissions needs updating',@new_request_id);
SELECT @new_request_id AS submitted_request_id;
CALL sp_resolve_correction(@new_request_id,2,'Approved','Sign update verified by campus admin');
SELECT request_id,status,resolved_by_admin_user_id,resolution_date
FROM correction_request WHERE request_id=@new_request_id;
SELECT action_type,notes,admin_user_id,request_id
FROM admin_log WHERE request_id=@new_request_id;

SELECT fn_walk_minutes(240,60.00) AS calculated_walk_minutes;
SELECT fn_route_is_stale(CURRENT_DATE - INTERVAL 120 DAY,CURRENT_DATE,90) AS route_is_stale;

SELECT b.building_name,l.location_name,c.category_name,lc.is_primary_category
FROM location l JOIN building b ON b.building_id=l.building_id
JOIN location_category lc ON lc.location_id=l.location_id
JOIN category c ON c.category_id=lc.category_id
ORDER BY l.location_id,c.category_id;

SELECT sp.point_name,l.location_name,re.distance_meters,re.estimated_walk_minutes,
       fn_route_is_stale(re.last_calculated_date,CURRENT_DATE,90) AS is_stale
FROM route_estimate re JOIN starting_point sp ON sp.starting_point_id=re.starting_point_id
JOIN location l ON l.location_id=re.location_id;

SELECT cr.request_id,cr.status,submitter.full_name AS submitted_by,
       resolver.full_name AS resolved_by,cr.date_submitted,cr.resolution_date
FROM correction_request cr
JOIN app_user submitter ON submitter.user_id=cr.submitted_by_user_id
LEFT JOIN app_user resolver ON resolver.user_id=cr.resolved_by_admin_user_id
ORDER BY cr.request_id;

SELECT search_term,result_found,l.location_name,search_date
FROM search_log sl LEFT JOIN location l ON l.location_id=sl.location_id
ORDER BY search_log_id;

SELECT l.location_name,oh.day_of_week,oh.opening_time,oh.closing_time,oh.is_closed_all_day
FROM operating_hours oh JOIN location l ON l.location_id=oh.location_id
ORDER BY l.location_id,oh.day_of_week;

-- Phase 1 is the requirements/case-study phase; its functional requirements are
-- represented here through the directory, route, hours, search, staff, correction,
-- and audit tables and the business rules enforced by constraints and routines.
