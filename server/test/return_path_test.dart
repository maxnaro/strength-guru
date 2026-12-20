import 'package:strength_guru_server/application.dart';
import 'package:test/test.dart';

void main() {
  group('safeReturnPath', () {
    test('keeps exact top-level app routes', () {
      expect(safeReturnPath('/today'), '/today');
      expect(safeReturnPath('/progress'), '/progress');
      expect(safeReturnPath('/profile'), '/profile');
      expect(safeReturnPath('/'), '/');
    });

    test('accepts nested app routes on a segment boundary', () {
      expect(safeReturnPath('/history/abc'), '/history/abc');
      expect(safeReturnPath('/settings/invitations'), '/settings/invitations');
      expect(safeReturnPath('/plan/review?x=1'), '/plan/review?x=1');
      expect(safeReturnPath('/new/describe'), '/new/describe');
      expect(safeReturnPath('/history'), '/history');
    });

    test('rejects prefixes that are not a full segment', () {
      expect(safeReturnPath('/historyx'), '/');
      expect(safeReturnPath('/swapper'), '/');
    });

    test('rejects unknown routes', () {
      expect(safeReturnPath('/program'), '/');
      expect(safeReturnPath('/admin/users'), '/');
    });

    test('rejects protocol-relative, backslash, control and absolute URLs', () {
      expect(safeReturnPath('//evil'), '/');
      expect(safeReturnPath('/new\\evil'), '/');
      expect(safeReturnPath('/history/\x07abc'), '/');
      expect(safeReturnPath('https://evil.example/history'), '/');
      expect(safeReturnPath('/\\evil'), '/');
    });

    test('rejects non-string and relative values', () {
      expect(safeReturnPath(null), '/');
      expect(safeReturnPath(42), '/');
      expect(safeReturnPath('history/abc'), '/');
    });
  });
}
