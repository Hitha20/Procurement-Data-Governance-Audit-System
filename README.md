# Procurement Data Governance & Audit System

A SQL Server (T-SQL) data governance system that enforces data quality controls on procurement records — validating incoming purchase orders, flagging anomalies, and maintaining a complete audit trail. Built to demonstrate the system controls and audit guidelines required around an enterprise ERP system.

## Overview

This project answers a core systems question: **how do you keep an ERP's data trustworthy?**

It implements a three-layer governance model — preventive controls that stop bad data at the gate, detective controls that flag suspicious records, and a full audit trail so every action is traceable and accountable.

## The Governance Model

**1. Preventive Controls (the gates)**
Every incoming purchase order is validated against data quality rules. Records that pass go to a clean "source of truth" table; records that fail are routed to a rejected table, each tagged with the specific reason it failed. The clean table also enforces constraints at the schema level (NOT NULL on required fields, CHECK constraints on amounts).

Validation rules:
- Reject records with a missing vendor name
- Reject records with an invalid amount (zero or negative)
- Reject records with a missing quantity
- Reject records with a missing approver (approval control)
- Reject duplicate purchase order IDs

**2. Detective Controls (the alarms)**
Beyond the validation gates, statistical anomaly detection flags purchase orders whose amount exceeds three times the average — catching the subtle problems basic validation misses, such as a misplaced decimal or a potentially fraudulent order.

**3. Audit Trail (accountability)**
Every action in the system is logged — what happened, how many records were affected, and when — so the entire process is traceable for compliance and review.

## Results

Running the system on a test set of 11 procurement records:

| Metric | Result |
|--------|--------|
| Total records processed | 11 |
| Passed all controls | 6 |
| Rejected (with reasons) | 5 |
| Anomalies flagged | 1 (a $50,000 order, >3x average) |
| Audit actions logged | 4 (load, validation pass, validation fail, anomaly check) |

Rejection breakdown: duplicate PO ID, missing vendor, negative amount, missing quantity, missing approver — each routed to the rejected table with its documented reason.

## Database Structure

- `raw_purchase_orders` — staging table where incoming data first lands
- `clean_purchase_orders` — validated source-of-truth table with built-in constraints
- `rejected_records` — failed records, each with a rejection reason
- `audit_log` — a complete log of every system action

## Tools & Techniques

- **SQL Server (T-SQL)** — the full governance system
- **Schema-level constraints** — NOT NULL and CHECK constraints as preventive controls
- **Validation logic** — rule-based record routing
- **Statistical anomaly detection** — flagging values beyond a threshold
- **Audit logging** — traceable action history

## Business Application

This is directly applicable to enterprise and institutional ERP systems. For a procurement environment, the same controls ensure bad data never enters the ERP, flag unusual or duplicate vendor transactions before approval, and maintain an audit trail for compliance. Because an ERP is the single source of truth that every department depends on, governance controls like these are what keep downstream reporting and decision-making reliable. Preventing bad data at the entry point is far cheaper and safer than correcting it after it has propagated through the system.

## How to Run

1. Open the script in SQL Server Management Studio (SSMS)
2. Connect to a SQL Server instance
3. Execute the script (F5) — it creates its own tables and is safe to re-run
4. Review the results: clean records, rejected records, the audit log, and a data quality summary

## Future Enhancements

- Trigger-based real-time validation as records are inserted
- Configurable, data-driven validation rules rather than hard-coded checks
- Role-based access controls on who can modify which records
- Integration with a live ERP feed and automated alerting on rejection spikes
