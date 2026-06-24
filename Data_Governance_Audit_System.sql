/* ============================================================================
   DATA GOVERNANCE & AUDIT SYSTEM FOR PROCUREMENT DATA
   Author: Hitha Mahesh Gowda
   
   PURPOSE: Demonstrates system controls and audit guidelines for an ERP-style
   procurement system. Validates incoming purchase orders against data quality
   rules (preventive controls), logs every action (audit trail), and flags
   anomalies (detective controls).
   
   ============================================================================ */

-- ============================================================================
-- SECTION 1: SETUP - Create the database structure
-- ============================================================================

-- Drop tables if they already exist (so you can re-run this script cleanly)
IF OBJECT_ID('audit_log', 'U') IS NOT NULL DROP TABLE audit_log;
IF OBJECT_ID('clean_purchase_orders', 'U') IS NOT NULL DROP TABLE clean_purchase_orders;
IF OBJECT_ID('rejected_records', 'U') IS NOT NULL DROP TABLE rejected_records;
IF OBJECT_ID('raw_purchase_orders', 'U') IS NOT NULL DROP TABLE raw_purchase_orders;
GO

-- The STAGING table: where data first lands. May contain errors.
CREATE TABLE raw_purchase_orders (
    po_id           VARCHAR(20),
    vendor_name     VARCHAR(100),
    order_date      VARCHAR(20),       -- intentionally text to simulate messy input
    amount          DECIMAL(12,2),
    quantity        INT,
    category        VARCHAR(50),
    approver        VARCHAR(50)
);
GO

-- The CLEAN table: only validated records make it here. This is the "source of truth."
CREATE TABLE clean_purchase_orders (
    po_id           VARCHAR(20) PRIMARY KEY,
    vendor_name     VARCHAR(100) NOT NULL,
    order_date      DATE NOT NULL,
    amount          DECIMAL(12,2) NOT NULL CHECK (amount > 0),
    quantity        INT NOT NULL CHECK (quantity > 0),
    category        VARCHAR(50) NOT NULL,
    approver        VARCHAR(50) NOT NULL,
    loaded_at       DATETIME DEFAULT GETDATE()
);
GO

-- The REJECTED table: records that failed validation, with the reason why
CREATE TABLE rejected_records (
    reject_id       INT IDENTITY(1,1) PRIMARY KEY,
    po_id           VARCHAR(20),
    vendor_name     VARCHAR(100),
    amount          DECIMAL(12,2),
    rejection_reason VARCHAR(200),
    rejected_at     DATETIME DEFAULT GETDATE()
);
GO

-- The AUDIT LOG: records every significant action in the system
CREATE TABLE audit_log (
    audit_id        INT IDENTITY(1,1) PRIMARY KEY,
    action_type     VARCHAR(50),
    table_affected  VARCHAR(50),
    record_count    INT,
    performed_by    VARCHAR(50),
    action_detail   VARCHAR(300),
    action_time     DATETIME DEFAULT GETDATE()
);
GO

-- ============================================================================
-- SECTION 2: LOAD TEST DATA (including deliberately bad records)
-- ============================================================================

INSERT INTO raw_purchase_orders VALUES
('PO001', 'Acme Corp',     '2024-01-15', 1500.00,  10, 'IT Hardware',  'jsmith'),
('PO002', 'Beta Supplies', '2024-01-16', 2300.50,   5, 'Lab Supplies', 'mjones'),
('PO003', NULL,            '2024-01-17',  800.00,   3, 'Office',       'jsmith'),  -- BAD: no vendor
('PO004', 'Delta Inc',     '2024-01-18', -500.00,   2, 'Facilities',   'mjones'),  -- BAD: negative amount
('PO005', 'Echo Ltd',      '2024-01-19', 1200.00, NULL, 'IT Hardware', 'jsmith'),  -- BAD: no quantity
('PO001', 'Acme Corp',     '2024-01-15', 1500.00,  10, 'IT Hardware',  'jsmith'),  -- BAD: duplicate
('PO006', 'Foxtrot Co',    '2024-01-20', 50000.00,  1, 'IT Hardware',  'jsmith'),  -- ANOMALY: very high
('PO007', 'Gamma LLC',     '2024-01-21',  950.00,   8, 'Lab Supplies', NULL),       -- BAD: no approver
('PO008', 'Hotel Vendors', '2024-01-22', 3200.00,  12, 'Facilities',   'mjones'),
('PO009', 'India Tech',    '2024-01-23', 1800.00,   6, 'IT Hardware',  'jsmith'),
('PO010', 'Juliet Foods',  '2024-01-24', 2750.00,  20, 'Food Service', 'mjones');
GO

-- Log this load action in the audit trail
INSERT INTO audit_log (action_type, table_affected, record_count, performed_by, action_detail)
SELECT 'DATA_LOAD', 'raw_purchase_orders', COUNT(*), SYSTEM_USER, 'Initial load of raw procurement data'
FROM raw_purchase_orders;
GO

-- ============================================================================
-- SECTION 3: PREVENTIVE CONTROLS - Validate and route records
-- Records that PASS go to clean table. Records that FAIL go to rejected table.
-- ============================================================================

-- Step 3a: Capture all the BAD records into rejected_records, with reasons

-- Missing vendor name
INSERT INTO rejected_records (po_id, vendor_name, amount, rejection_reason)
SELECT po_id, vendor_name, amount, 'Missing vendor name'
FROM raw_purchase_orders WHERE vendor_name IS NULL;

-- Invalid (negative or zero) amount
INSERT INTO rejected_records (po_id, vendor_name, amount, rejection_reason)
SELECT po_id, vendor_name, amount, 'Invalid amount: must be greater than zero'
FROM raw_purchase_orders WHERE amount <= 0;

-- Missing quantity
INSERT INTO rejected_records (po_id, vendor_name, amount, rejection_reason)
SELECT po_id, vendor_name, amount, 'Missing quantity'
FROM raw_purchase_orders WHERE quantity IS NULL;

-- Missing approver
INSERT INTO rejected_records (po_id, vendor_name, amount, rejection_reason)
SELECT po_id, vendor_name, amount, 'Missing approver: violates approval control'
FROM raw_purchase_orders WHERE approver IS NULL;

-- Duplicate records (same po_id appearing more than once)
INSERT INTO rejected_records (po_id, vendor_name, amount, rejection_reason)
SELECT po_id, MAX(vendor_name), MAX(amount), 'Duplicate purchase order ID'
FROM raw_purchase_orders
GROUP BY po_id
HAVING COUNT(*) > 1;
GO

-- Step 3b: Load only the CLEAN records (those passing ALL rules) into the clean table
INSERT INTO clean_purchase_orders (po_id, vendor_name, order_date, amount, quantity, category, approver)
SELECT 
    po_id, vendor_name, TRY_CAST(order_date AS DATE), amount, quantity, category, approver
FROM raw_purchase_orders r
WHERE 
    vendor_name IS NOT NULL
    AND amount > 0
    AND quantity IS NOT NULL
    AND approver IS NOT NULL
    AND po_id NOT IN (
        SELECT po_id FROM raw_purchase_orders GROUP BY po_id HAVING COUNT(*) > 1
    );
GO

-- Log the validation results in the audit trail
INSERT INTO audit_log (action_type, table_affected, record_count, performed_by, action_detail)
SELECT 'VALIDATION_PASS', 'clean_purchase_orders', COUNT(*), SYSTEM_USER, 'Records passing all data quality rules'
FROM clean_purchase_orders;

INSERT INTO audit_log (action_type, table_affected, record_count, performed_by, action_detail)
SELECT 'VALIDATION_FAIL', 'rejected_records', COUNT(*), SYSTEM_USER, 'Records failing one or more data quality rules'
FROM rejected_records;
GO

-- ============================================================================
-- SECTION 4: DETECTIVE CONTROLS - Anomaly detection
-- Flag clean records that are statistically unusual (potential errors/fraud)
-- ============================================================================

-- Find orders whose amount is more than 3x the average (possible data entry error or fraud)
DECLARE @avg_amount DECIMAL(12,2);
SELECT @avg_amount = AVG(amount) FROM clean_purchase_orders;

SELECT 
    po_id,
    vendor_name,
    amount,
    @avg_amount AS avg_amount,
    'HIGH VALUE ANOMALY: exceeds 3x average' AS flag
FROM clean_purchase_orders
WHERE amount > (@avg_amount * 3);

-- Log the anomaly check
INSERT INTO audit_log (action_type, table_affected, record_count, performed_by, action_detail)
SELECT 'ANOMALY_CHECK', 'clean_purchase_orders', COUNT(*), SYSTEM_USER, 'High-value anomaly detection (>3x average)'
FROM clean_purchase_orders
WHERE amount > ((SELECT AVG(amount) FROM clean_purchase_orders) * 3);
GO

-- ============================================================================
-- SECTION 5: REPORTING - View the results of the governance system
-- ============================================================================

PRINT '===== CLEAN RECORDS (passed all controls) =====';
SELECT * FROM clean_purchase_orders ORDER BY po_id;

PRINT '===== REJECTED RECORDS (with reasons) =====';
SELECT po_id, vendor_name, amount, rejection_reason FROM rejected_records ORDER BY po_id;

PRINT '===== AUDIT LOG (every action recorded) =====';
SELECT action_type, table_affected, record_count, action_detail, action_time 
FROM audit_log ORDER BY audit_id;

PRINT '===== DATA QUALITY SUMMARY =====';
SELECT 
    (SELECT COUNT(*) FROM raw_purchase_orders) AS total_raw,
    (SELECT COUNT(*) FROM clean_purchase_orders) AS passed,
    (SELECT COUNT(*) FROM rejected_records) AS rejected,
    CAST( (SELECT COUNT(*) FROM clean_purchase_orders) * 100.0 / (SELECT COUNT(*) FROM raw_purchase_orders) AS DECIMAL(5,1)) AS pass_rate_pct;
GO
