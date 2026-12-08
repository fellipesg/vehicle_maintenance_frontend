import 'login_portal.dart';

/// Uma área que o e-mail tentado abre de verdade, como o 403 `WRONG_PORTAL` do
/// backend conta em `data.portals` — na ordem do hub.
///
/// O `portal` é o slug que o app manda em `POST /login`; o `label` é o rótulo do
/// perfil que o backend já usa no site. O app prefere o próprio texto de
/// [LoginPortal] e só cai no `label` se um dia a API citar uma área que esta
/// versão do app não conhece.
class PortalHint {
  const PortalHint({required this.portal, required this.label});

  final String portal;
  final String label;

  /// Nulo quando o slug não é de nenhuma área conhecida por esta versão.
  LoginPortal? get loginPortal {
    for (final candidate in LoginPortal.values) {
      if (candidate.apiValue == portal) {
        return candidate;
      }
    }

    return null;
  }

  /// Nome da área para mostrar na tela ("Área da Oficina").
  String get title => loginPortal?.title ?? label;

  /// `false` para área que o app não abre — hoje o Painel administrador, que é
  /// só web, e qualquer slug que esta versão não conheça.
  bool get isReachableInApp => loginPortal?.showInHub ?? false;

  /// Tolera campo ausente ou nulo: `null` quando não dá para identificar a área.
  static PortalHint? fromJson(dynamic json) {
    if (json is! Map) {
      return null;
    }

    final portal = json['portal']?.toString().trim() ?? '';
    if (portal.isEmpty) {
      return null;
    }

    final label = json['label']?.toString().trim() ?? '';

    return PortalHint(
      portal: portal,
      label: label.isEmpty ? portal : label,
    );
  }

  /// Lê `data.portals` de um corpo de erro, ignorando o que não dá para ler.
  static List<PortalHint> listFrom(dynamic portals) {
    if (portals is! List) {
      return const [];
    }

    return portals
        .map(PortalHint.fromJson)
        .whereType<PortalHint>()
        .toList(growable: false);
  }
}
