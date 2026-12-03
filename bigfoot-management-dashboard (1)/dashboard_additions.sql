/* =====================================================================
   BIGFOOT Registration System - dashboard additions (run AFTER schema v2)
   Adds what the management website needs that version 2 does not have:
     1. vw_EmployeeList              employee list for the registration page (no password hashes)
     2. usp_CheckoutReasons          main reasons for check-out in the last N days
     3. usp_TopCheckoutEmployees     the top X% of employees by check-outs in the last N days
     4. usp_EmployeeCheckoutDetail   one employee: reasons breakdown + individual check-outs

   Counting rules used by 2-4 (change them here if management wants something different):
     - only employee check-outs (Action = 'OUT'), not voided
     - only check-outs the employee did themselves at the kiosk (EntryMethod = 'Kiosk'),
       so an admin's "forced check-out" never counts against someone
     - @ExcludeLunch = 1 leaves out reasons that start with "Lunch" (e.g. "Lunch / break")
     - "top X%" is X% of ACTIVE employees, rounded up (3% of 62 = 2 people, 3% of 20 = 1 person)
     - ties at the cut-off are broken by name

   NOT TESTED against a live SQL Server yet - run on a copy first.
   ===================================================================== */
USE BigfootRegistration;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

CREATE OR ALTER VIEW dbo.vw_EmployeeList AS
SELECT e.EmployeeId, e.EmployeeCode, e.FullName, e.Email, e.Mobile, e.Department, e.StaffType,
       e.IsActive, e.CreatedAt,
       d.AccessRole,                                   -- NULL = no dashboard access
       CAST(ISNULL(d.IsActive, 0) AS BIT) AS AccessActive,
       d.LastLoginAt, d.LockedUntil
FROM dbo.Employees e
LEFT JOIN dbo.DashboardAccess d ON d.EmployeeId = e.EmployeeId;
GO

CREATE OR ALTER PROCEDURE dbo.usp_CheckoutReasons
    @Days INT = 30, @ExcludeLunch BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @since DATETIME2(0) = DATEADD(DAY, -@Days, SYSDATETIME());
    SELECT a.Reason, COUNT(*) AS Times
      FROM dbo.EmployeeAttendance a
     WHERE a.Action = 'OUT' AND a.IsVoid = 0 AND a.EntryMethod = 'Kiosk'
       AND a.LoggedAt >= @since
       AND (@ExcludeLunch = 0 OR a.Reason NOT LIKE N'Lunch%')
     GROUP BY a.Reason
     ORDER BY Times DESC, a.Reason;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_TopCheckoutEmployees
    @Days INT = 30, @TopPercent DECIMAL(5,2) = 3, @ExcludeLunch BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @since DATETIME2(0) = DATEADD(DAY, -@Days, SYSDATETIME());
    DECLARE @active INT = (SELECT COUNT(*) FROM dbo.Employees WHERE IsActive = 1);
    DECLARE @n INT = CASE WHEN @active = 0 THEN 0
                          ELSE CAST(CEILING(@active * @TopPercent / 100.0) AS INT) END;
    ;WITH o AS (
        SELECT a.EmployeeId, a.Reason, a.LoggedAt
          FROM dbo.EmployeeAttendance a
         WHERE a.Action = 'OUT' AND a.IsVoid = 0 AND a.EntryMethod = 'Kiosk'
           AND a.LoggedAt >= @since
           AND (@ExcludeLunch = 0 OR a.Reason NOT LIKE N'Lunch%')
    ), c AS (
        SELECT EmployeeId, COUNT(*) AS Checkouts, MAX(LoggedAt) AS LastCheckout
          FROM o GROUP BY EmployeeId
    )
    SELECT TOP (@n)
           e.EmployeeId, e.EmployeeCode, e.FullName, e.Department, e.StaffType,
           c.Checkouts, c.LastCheckout,
           (SELECT TOP 1 x.Reason FROM o x WHERE x.EmployeeId = c.EmployeeId
             GROUP BY x.Reason ORDER BY COUNT(*) DESC, x.Reason) AS TopReason,
           @n AS GroupSize, @active AS ActiveEmployees
      FROM c
      JOIN dbo.Employees e ON e.EmployeeId = c.EmployeeId
     WHERE e.IsActive = 1
     ORDER BY c.Checkouts DESC, e.FullName;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_EmployeeCheckoutDetail
    @EmployeeId INT, @Days INT = 30, @ExcludeLunch BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @since DATETIME2(0) = DATEADD(DAY, -@Days, SYSDATETIME());
    /* result set 1: why this person checked out */
    SELECT a.Reason, COUNT(*) AS Times
      FROM dbo.EmployeeAttendance a
     WHERE a.EmployeeId = @EmployeeId AND a.Action = 'OUT' AND a.IsVoid = 0 AND a.EntryMethod = 'Kiosk'
       AND a.LoggedAt >= @since AND (@ExcludeLunch = 0 OR a.Reason NOT LIKE N'Lunch%')
     GROUP BY a.Reason
     ORDER BY Times DESC, a.Reason;
    /* result set 2: each check-out */
    SELECT a.AttendanceId, a.LoggedAt, a.Reason, a.Location, a.PersonMet
      FROM dbo.EmployeeAttendance a
     WHERE a.EmployeeId = @EmployeeId AND a.Action = 'OUT' AND a.IsVoid = 0 AND a.EntryMethod = 'Kiosk'
       AND a.LoggedAt >= @since AND (@ExcludeLunch = 0 OR a.Reason NOT LIKE N'Lunch%')
     ORDER BY a.LoggedAt DESC;
END
GO

/* TRY THESE
-- EXEC dbo.usp_TopCheckoutEmployees @Days = 30, @TopPercent = 3;
-- EXEC dbo.usp_CheckoutReasons @Days = 30;
-- EXEC dbo.usp_EmployeeCheckoutDetail @EmployeeId = 17, @Days = 30;
-- SELECT * FROM dbo.vw_EmployeeList;
*/
