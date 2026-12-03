# IAM Identity Lifecycle & QA Lab

A small, local IAM lab (Keycloak + Docker) simulating employee
identity lifecycle management (Joiner–Mover–Leaver) for a fictional
company, built to demonstrate the bridge between IAM engineering and
manual/automated QA.

Every architectural decision with a real trade-off is recorded as an
individual, numbered Architecture Decision Record in
[`docs/decisions/`](docs/decisions/) — not just what was built, but
why, what alternatives were considered, and what was found empirically
along the way.

## Status

- [x] Business scenario ([`docs/business-scenario.md`](docs/business-scenario.md))
- [x] Requirements baseline — 17 requirements ([`docs/requirements.md`](docs/requirements.md))
- [x] IAM architecture design — realm, clients, groups, roles, token
      model ([`docs/architecture.md`](docs/architecture.md), 7 ADRs)
- [x] Local environment — Docker + Keycloak 26.7.3, with the realm
      configuration reproducible via `keycloak/realm-export.json`
- [x] JML identity lifecycle automation (PowerShell) — REQ-007
      through REQ-012, all implemented and empirically verified:
  - [x] Joiner (`provision-users.ps1`) — identity creation, department
        and role assignment, idempotent
  - [x] Mover (`update-users.ps1`) — independent department and role
        change handling, idempotent
  - [x] Leaver (`deprovision-users.ps1`) — account deactivation,
        access revocation, and session revocation (the session
        revocation mechanism was verified empirically against live
        Keycloak behavior, not assumed — see `docs/architecture.md`
        Section 10)
- [x] Protected API (`acme-api`, Spring Boot 4.1.1) — OAuth2 Resource
      Server against Keycloak token introspection, 5 endpoints,
      verified end-to-end with real tokens (positive and negative
      cases for each):
  - [x] `/api/whoami` — REQ-012 baseline (any active token)
  - [x] `/api/it/data` — REQ-013 (department-based, group only)
  - [x] `/api/finance/data` — REQ-014 (department-based, group only)
  - [x] `/api/manager/dashboard` — REQ-015 (role only, independent
        of department)
  - [x] `/api/it/admin` — REQ-016 (group AND role together)
- [x] Test strategy ([`testing/test-strategy.md`](testing/test-strategy.md))
- [x] Test scenarios and manual test cases — 31 test cases,
      fully executed ([`testing/test-cases.md`](testing/test-cases.md))
- [x] Defect reports — 5 defects found during execution; 4 fixed,
      retested, and closed with regression evidence, 1 open (BUG-005)
      ([`testing/defects/`](testing/defects/)):
  - BUG-001 — username collision on duplicate first names (fixed
    per [ADR-0007](docs/decisions/0007-username-generation-strategy.md))
  - BUG-002 — Mover restored access for a Terminated employee
    (security-relevant; fixed by adding status-scoped responsibility
    to the Mover — see `docs/architecture.md` Section 8)
  - BUG-003 — role reconciliation reported "already correct" while
    the `employee` role was actually missing
  - BUG-004 — Joiner log showed a computed, not actual, username for
    already-existing employees
  - BUG-005 — Joiner creates identities for Terminated employees
    (open; found by an end-to-end re-run from an empty state)
- [x] Regression testing — re-executed after each fix, alongside the
      initial full run
- [x] API testing — Postman collection covering authentication and
      authorization ([`postman/iam-qa-lab.postman_collection.json`](postman/iam-qa-lab.postman_collection.json))
- [x] Automated tests (Java 21 + JUnit 6 + REST Assured) — 11
      automated tests covering authorization (REQ-013–016) and
      session/token validity (REQ-012), the same API-testable
      subset as the Postman collection
      ([`automation/`](automation/))

## Prerequisites

Docker, PowerShell 7, JDK 21 and Maven. Tested with Docker 29.7.2,
PowerShell 7.7.0, Temurin JDK 21.0.12 and Maven 3.9.16 on Windows 11.

## Local Setup

Most steps are automated from committed artifacts. Four are deliberately
manual, because the repository never stores real credentials.

1. `Copy-Item .env.example .env` and set `KC_ADMIN_PASSWORD` to any
   local value.
2. `docker compose up -d` starts Keycloak 26.7.3 and imports the `acme`
   realm from `keycloak/realm-export.json` (groups, roles, clients, the
   `audience-acme-api` scope, the `employeeId` User Profile declaration
   and the provisioner's role assignments). Client secrets are masked in
   the export, so Keycloak generates new ones.
3. **Manual:** Admin Console (http://localhost:8080) -> Clients ->
   `acme-provisioner` -> Credentials. Copy the secret into `.env` as
   `KEYCLOAK_CLIENT_SECRET`.
4. From the repository root: `.\scripts\provision-users.ps1`. It creates
   the identities from `data/employees.csv`. Usernames follow ADR-0007
   (`FirstName-EmployeeID`, e.g. `nikos-e002`).
5. **Manual:** for each created user, set a password in the Admin Console
   (Users -> user -> Credentials, Temporary: Off).
6. **Manual:** assign the realm role `it-admin` to `nikos-e002`
   (Users -> Role mapping). It is never granted automatically (REQ-006),
   and TC-023 depends on it.
7. **Manual:** copy the `acme-api` secret (Clients -> `acme-api` ->
   Credentials) into the `ACME_API_CLIENT_SECRET` environment variable,
   then `cd acme-api && mvn spring-boot:run` (port 8081).
8. Postman: import `postman/iam-qa-lab.postman_collection.json` and fill
   the `REPLACE_ME` passwords. Automated tests: set `NIKOS_PASSWORD`,
   `GIORGOS_PASSWORD` and `MARIA_PASSWORD`, then
   `cd automation && mvn test`.

Verified on 27 November 2026: importing `realm-export.json` into a clean
Keycloak container, and the 11 automated tests against a running
environment. The full sequence from an empty state has not been re-run end
to end.

## Repository structure

```
docs/
├── business-scenario.md
├── requirements.md
├── architecture.md
└── decisions/          # individual ADRs
keycloak/
└── realm-export.json   # reproducible IAM configuration (no human users)
data/
└── employees.csv       # HR source feed
scripts/                # PowerShell JML automation
acme-api/                # Spring Boot protected resource
testing/
├── test-strategy.md
├── test-scenarios.md
├── test-cases.md        # 31 test cases, fully executed
└── defects/              # BUG-001 through BUG-005
postman/
└── iam-qa-lab.postman_collection.json
automation/              # Java + JUnit + REST Assured tests
docker-compose.yml
```

## Tech stack

- **Keycloak 26.7.3** (Docker) — identity provider / target system
- **PowerShell** — JML provisioning automation, acting as the
  connector layer a real IGA product (e.g. One Identity Manager)
  would otherwise provide
- **Java 21 + Spring Boot 4.1.1** — `acme-api`, the protected resource
  that consumes the IAM model via token introspection
- **Postman** — manual API/IAM verification
- **Git / GitHub** — version control, with a commit history that
  follows the project's actual build order
