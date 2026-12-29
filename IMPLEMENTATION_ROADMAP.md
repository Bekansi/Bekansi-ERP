# BEKANSI FURNITURE ERP - Implementation Roadmap

## Phase 0

Repository, architecture, requirements, and baseline evidence.
Phase 0 status: COMPLETE.

## Phase 1

Tenancy, organizations, identity, RBAC, RLS, audit, migration verification,
security testing, and build verification.

Phase 1 status: local foundation and database tests verified; owner acceptance
remains pending provider/key operations, operational hardening, and actual
business-posting integration.

## Phase 2

Phase 2 is authorized by the current owner assignment and is IN PROGRESS.
Implement in dependency order: organization and branch/warehouse master data;
users and workforce; customers and suppliers; product master data and units;
inventory ledger and transfers; financial master data; localization and
configuration. Every module requires backend authorization, tenant/branch
isolation, audit coverage, tests, and report evidence.

Current slice: branch-scoped warehouse master-data API (list/create) only.
No stock balances, stock movements, financial postings, tax rules, public
prices, or provider integration are implied by this slice.

## Subsequent Gates

No unresolved control may be bypassed to advance a module. Each milestone
requires working behavior, migration evidence, authorization, tests,
documentation, and explicit owner approval before any production use.
