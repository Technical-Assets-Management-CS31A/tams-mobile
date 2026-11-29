/// Loan [loanId], opened from Alerts: it sits on top of the Alerts tab, so
/// back returns there, even when it was opened from a push.
String alertLoanLocation(String loanId) =>
    '/alerts/loans/${Uri.encodeComponent(loanId)}';

/// Loan History (FR-2.5), opened from My Loans; back returns there.
const loanHistoryLocation = '/loans/history';

/// Loan [loanId], opened from My Loans; back returns there.
String myLoanLocation(String loanId) => '/loans/${Uri.encodeComponent(loanId)}';

String auditRoomLocation(String roomId) =>
    '/audit/rooms/${Uri.encodeComponent(roomId)}';

String auditScanLocation(String localAuditId) =>
    '/audit/scan/${Uri.encodeComponent(localAuditId)}';

String auditSummaryLocation(String localAuditId) =>
    '/audit/summary/${Uri.encodeComponent(localAuditId)}';

/// The signed-in account and Sign out, over the whole shell.
const profileLocation = '/profile';
