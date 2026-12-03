# Management site: API contract

The page (`bigfoot-management-dashboard.html`) works on sample data until `CONFIG.MOCK` is set to `false`
(top of the `<script>`) and `CONFIG.API_BASE` points at the real API. Everything below is what the page calls.

## Rules that matter
1. **The browser never sends `@ActorId`.** The API takes it from the logged-in session and passes it to every `usp_*` that needs it.
2. **Passwords are hashed by the API** (e.g. bcrypt) before reaching `PasswordHash`. The page sends the plain password; use HTTPS.
3. **Login order:** `usp_GetDashboardLogin` -> refuse if `LockedUntil` is in the future, or `AccessActive`/`EmployeeActive` is 0 -> check the hash -> `usp_RecordDashboardLogin(@EmployeeId, @Success)`.
4. The app's SQL account should only get EXECUTE on the procedures and SELECT on the views (not on `DashboardAccess`), as the schema comment says.
5. Errors: return HTTP 4xx with `{ "error": "message" }`. The page shows the message as is, so the `THROW` texts from the procedures can be passed straight through.
6. Admin-only endpoints (marked A) must check the session role, not only the page. `usp_RequireAdmin` already enforces it in SQL.

## Endpoints
| Method + path | Role | Calls | Returns |
|---|---|---|---|
| POST `/login` `{employeeCode,password}` | - | see rule 3 | `{employeeId,employeeCode,fullName,role,mustChangePassword}` + session cookie |
| GET `/me` | any | session | same object as login, 401 if not signed in |
| POST `/logout` | any | - | `{}` |
| POST `/change-password` `{newPassword}` | any | `usp_ChangeDashboardPassword` | `{}` |
| GET `/dashboard/summary` | any | `SELECT * FROM vw_TodaySummary` | one object |
| GET `/dashboard/onsite` | any | `SELECT * FROM vw_OnSiteNow` | array |
| GET `/dashboard/top-checkouts?days&percent&excludeLunch` | any | `usp_TopCheckoutEmployees` (new) | array |
| GET `/dashboard/employees/:id/checkouts?days&excludeLunch` | any | `usp_EmployeeCheckoutDetail` (new) | `{reasons:[...], log:[...]}` = result sets 1 and 2 |
| GET `/dashboard/checkout-reasons?days&excludeLunch` | any | `usp_CheckoutReasons` (new) | array |
| GET `/dashboard/employee-daily?days` | any | `vw_DailyEmployeeStats WHERE LogDate >= DATEADD(DAY,-@days,CAST(SYSDATETIME() AS DATE))` | array |
| GET `/dashboard/visitor-daily?days` | any | `vw_DailyVisitorStats WHERE VisitDate >= ...` | array |
| GET `/employees` | A | `SELECT * FROM vw_EmployeeList` (new) | array |
| POST `/employees` `{fullName,email,mobile,department,staffType,accessRole,password}` | A | `usp_RegisterEmployee`, then if `accessRole` is set `usp_GrantDashboardAccess` with the new `EmployeeId` | `{EmployeeId,EmployeeCode}` |
| PUT `/employees/:id` `{fullName,email,mobile,department,staffType}` | A | `usp_UpdateEmployee` | `{}` |
| POST `/employees/:id/active` `{isActive}` | A | `usp_SetEmployeeActive` | `{}` |
| POST `/employees/:id/access` `{role,password}` | A | `role` null -> `usp_RevokeDashboardAccess`; otherwise `usp_GrantDashboardAccess` (hash `password` if given; it also keeps the old hash if not) | `{}` |

`excludeLunch` is 0 or 1. Rows use the SQL column names exactly (e.g. `Checkouts`, `TopReason`, `LastCheckout`).
The "new" objects are in `dashboard_additions.sql` (run it after schema v2).

## Things to settle with the team
- The kiosk saves what a person types under "Others" into `Reason`. Each different text becomes its own row in the
  reasons chart, so decide whether to group them as "Others".
- Do employees check out at the end of the day at the kiosk, and with which reason? If yes, those check-outs will dominate
  the "highest check-outs" list and probably need excluding.
- `@ExcludeLunch` matches reasons that start with `Lunch`. Confirm the exact kiosk wording.
- "Top 3%" = 3% of **active** employees, rounded up. Say if management means something else.
- The check-outs-per-day chart uses `vw_DailyEmployeeStats`, which also counts forced (manual) check-outs;
  the top list does not. Small difference, but worth knowing.
