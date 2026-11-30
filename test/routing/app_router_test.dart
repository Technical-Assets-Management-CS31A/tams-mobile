import 'package:flutter_test/flutter_test.dart';
import 'package:tams_mobile/features/auth/domain/entities/user_role.dart';
import 'package:tams_mobile/routing/app_router.dart';
import 'package:tams_mobile/routing/locations.dart';

const _tabs = ['/approvals', '/loans', '/alerts', '/audit'];

void main() {
  group('authRedirect', () {
    test('not ready: everything goes to /splash', () {
      for (final loggedIn in [false, true]) {
        for (final location in ['/', '/login', ..._tabs, '/anything']) {
          expect(
            authRedirect(ready: false, loggedIn: loggedIn, location: location),
            '/splash',
          );
        }
        expect(
          authRedirect(ready: false, loggedIn: loggedIn, location: '/splash'),
          isNull,
        );
      }
    });

    test('signed out: everything goes to /login', () {
      for (final location in ['/', '/splash', ..._tabs, '/anything']) {
        expect(
          authRedirect(ready: true, loggedIn: false, location: location),
          '/login',
        );
      }
      expect(
        authRedirect(ready: true, loggedIn: false, location: '/login'),
        isNull,
      );
    });

    // Each role's tabs, home first; every other tab sends it home.
    const tabsByRole = {
      UserRole.admin: ['/approvals', '/loans', '/alerts', '/audit'],
      UserRole.instructor: ['/approvals', '/loans', '/alerts'],
      UserRole.custodian: ['/audit', '/alerts'],
      UserRole.techStaff: ['/audit', '/alerts'],
      UserRole.unknown: ['/alerts'],
    };

    test('signed in: /, /splash and /login go to the role\'s home tab', () {
      for (final MapEntry(key: role, value: tabs) in tabsByRole.entries) {
        expect(homeFor(role), tabs.first, reason: '$role');
        for (final location in ['/', '/splash', '/login']) {
          expect(
            authRedirect(
              ready: true,
              loggedIn: true,
              location: location,
              role: role,
            ),
            tabs.first,
            reason: '$role at $location',
          );
        }
      }
    });

    test('each role opens its own tabs and the screens inside them', () {
      const inside = {
        '/approvals': '/approvals',
        '/loans': '/loans/loan-1',
        '/alerts': '/alerts/loans/loan-1',
        '/audit': '/audit/rooms/r-1',
      };
      for (final MapEntry(key: role, value: tabs) in tabsByRole.entries) {
        for (final tab in tabs) {
          for (final location in {tab, inside[tab]!}) {
            expect(
              authRedirect(
                ready: true,
                loggedIn: true,
                location: location,
                role: role,
              ),
              isNull,
              reason: '$role at $location',
            );
          }
        }
      }
    });

    test('a tab the role does not have sends it home', () {
      const inside = {
        '/approvals': '/approvals',
        '/loans': '/loans/history',
        '/alerts': '/alerts',
        '/audit': '/audit/scan/a-1',
      };
      for (final MapEntry(key: role, value: tabs) in tabsByRole.entries) {
        for (final tab in _tabs.where((t) => !tabs.contains(t))) {
          for (final location in {tab, inside[tab]!}) {
            expect(
              authRedirect(
                ready: true,
                loggedIn: true,
                location: location,
                role: role,
              ),
              tabs.first,
              reason: '$role at $location',
            );
          }
        }
      }
    });

    test('signed in: leaving /splash or /login opens the pending screen', () {
      for (final location in ['/', '/splash', '/login']) {
        expect(
          authRedirect(
            ready: true,
            loggedIn: true,
            location: location,
            role: UserRole.instructor,
            pending: '/alerts/loans/loan-7',
          ),
          '/alerts/loans/loan-7',
          reason: location,
        );
      }
    });

    test("a pending screen the role can't open goes home instead", () {
      expect(
        authRedirect(
          ready: true,
          loggedIn: true,
          location: '/splash',
          role: UserRole.custodian,
          pending: '/approvals',
        ),
        '/audit',
      );
    });

    test('a pending screen waits for the splash and for sign-in', () {
      expect(
        authRedirect(
          ready: false,
          loggedIn: true,
          location: '/splash',
          role: UserRole.instructor,
          pending: '/alerts',
        ),
        isNull,
      );
      expect(
        authRedirect(
          ready: true,
          loggedIn: false,
          location: '/login',
          pending: '/alerts',
        ),
        isNull,
      );
    });

    test('every role can open its profile', () {
      for (final role in UserRole.values) {
        expect(
          authRedirect(
            ready: true,
            loggedIn: true,
            location: profileLocation,
            role: role,
          ),
          isNull,
          reason: '$role',
        );
      }
      expect(
        authRedirect(ready: true, loggedIn: false, location: profileLocation),
        '/login',
      );
    });

    test('only roles that approve can open a borrow request', () {
      final location = approvalRequestLocation('s-1');
      for (final role in UserRole.values) {
        expect(
          authRedirect(
            ready: true,
            loggedIn: true,
            location: location,
            role: role,
          ),
          role.canApprove ? isNull : homeFor(role),
          reason: '$role',
        );
      }
    });
  });
}
