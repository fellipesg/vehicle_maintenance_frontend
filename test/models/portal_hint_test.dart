import 'package:flutter_test/flutter_test.dart';
import 'package:vehicle_maintenance/models/login_portal.dart';
import 'package:vehicle_maintenance/models/portal_hint.dart';

void main() {
  group('PortalHint.fromJson', () {
    test('reads the pair the API sends', () {
      final hint = PortalHint.fromJson(const {
        'portal': 'oficina',
        'label': 'Oficina',
      });

      expect(hint, isNotNull);
      expect(hint!.portal, 'oficina');
      expect(hint.loginPortal, LoginPortal.oficina);
      expect(hint.title, 'Área da Oficina');
      expect(hint.isReachableInApp, isTrue);
    });

    test('falls back to the slug when the label is missing or null', () {
      expect(
          PortalHint.fromJson(const {'portal': 'lojista'})!.label, 'lojista');
      expect(
        PortalHint.fromJson(const {'portal': 'lojista', 'label': null})!.label,
        'lojista',
      );
    });

    test('prefers the app wording over the API label', () {
      // O app não mantém um segundo glossário, mas também não deixa o texto da
      // API mandar na tela quando ele conhece a área.
      final hint = PortalHint.fromJson(const {
        'portal': 'usuario',
        'label': 'Proprietário',
      });

      expect(hint!.title, LoginPortal.usuario.title);
    });

    test('keeps an unknown area readable instead of dropping it', () {
      final hint = PortalHint.fromJson(const {
        'portal': 'seguradora',
        'label': 'Seguradora',
      });

      expect(hint, isNotNull);
      expect(hint!.loginPortal, isNull);
      expect(hint.title, 'Seguradora');
      expect(
        hint.isReachableInApp,
        isFalse,
        reason: 'esta versão do app não tem tela para essa área',
      );
    });

    test('admin is named but not reachable: the panel is web-only', () {
      final hint = PortalHint.fromJson(const {
        'portal': 'admin',
        'label': 'Administrador',
      });

      expect(hint!.loginPortal, LoginPortal.admin);
      expect(hint.isReachableInApp, isFalse);
    });

    test('returns null for anything it cannot identify', () {
      expect(PortalHint.fromJson(null), isNull);
      expect(PortalHint.fromJson('oficina'), isNull);
      expect(PortalHint.fromJson(const {}), isNull);
      expect(PortalHint.fromJson(const {'portal': '  '}), isNull);
      expect(PortalHint.fromJson(const {'label': 'Oficina'}), isNull);
    });
  });

  group('PortalHint.listFrom', () {
    test('keeps the order the API sent, which is the hub order', () {
      final hints = PortalHint.listFrom(const [
        {'portal': 'lojista', 'label': 'Lojista'},
        {'portal': 'oficina', 'label': 'Oficina'},
      ]);

      expect(
        hints.map((h) => h.loginPortal).toList(),
        [LoginPortal.lojista, LoginPortal.oficina],
      );
    });

    test('skips the entries it cannot read and tolerates a non-list', () {
      final hints = PortalHint.listFrom(const [
        {'portal': 'oficina', 'label': 'Oficina'},
        {'label': 'sem slug'},
        'texto solto',
        null,
      ]);

      expect(hints, hasLength(1));
      expect(hints.single.loginPortal, LoginPortal.oficina);
      expect(PortalHint.listFrom(null), isEmpty);
      expect(PortalHint.listFrom(const {}), isEmpty);
    });
  });
}
