/// Situação da análise do cadastro da oficina, como a API conta em
/// `workshop_status` do usuário (`/me`, login e cadastro) — o mesmo vocabulário
/// do `App\Enums\WorkshopStatus` e do admin na web.
///
/// Existe para o app avisar a espera **antes** do formulário. Sem isso a pessoa
/// só descobria no 403 do `EnsureWorkshopApproved`, depois de preencher a OS
/// inteira (o aviso reativo continua lá, em `workshopUnderReviewMessage`).
enum WorkshopReviewStatus {
  /// A resposta não trouxe a chave. É o que acontece em conta que não é de
  /// oficina e no usuário gravado antes de a API passar a mandar o campo, que
  /// segue em `SharedPreferences` até o próximo `/me`. Não dá para afirmar
  /// nada, então o app não esconde nada e deixa o 403 reativo resolver.
  unknown,

  /// Chave presente com `null`: conta de oficina que ainda não cadastrou a
  /// oficina. O portão do backend deixa passar de propósito — não há o que
  /// conferir —, então **não** é espera de aprovação: quem cai aqui precisa
  /// cadastrar a oficina no site, não aguardar.
  notRegistered,

  /// Em análise: a API recusa toda escrita com 403 até a equipe aprovar.
  pending,

  approved,

  /// Recusada. O portão é o mesmo do `pending` (o middleware libera só a
  /// oficina aprovada), mas dizer "em análise" aqui seria mentira: não há
  /// espera, há uma resposta.
  rejected;

  /// `true` nos dois estados em que `EnsureWorkshopApproved` recusa escrita.
  /// [unknown] e [notRegistered] ficam de fora de propósito: no primeiro o app
  /// não sabe, no segundo a escrita passa pelo portão.
  bool get blocksWrites =>
      this == WorkshopReviewStatus.pending ||
      this == WorkshopReviewStatus.rejected;

  /// Título do aviso, no mesmo vocabulário de "Minha oficina" na web, para
  /// quem usa os dois não achar que são coisas diferentes.
  String get noticeTitle => switch (this) {
        WorkshopReviewStatus.rejected => 'Cadastro recusado',
        _ => 'Oficina em análise',
      };

  /// O motivo da recusa (`workshops.review_notes`) não vem na API, então o
  /// texto é genérico e manda falar com a equipe pelo site — que é também
  /// onde o cadastro da oficina se resolve.
  String get noticeMessage => switch (this) {
        WorkshopReviewStatus.rejected =>
          'Não conseguimos confirmar o CNPJ desta oficina. Fale com a equipe '
              'pelo site para entender o motivo.',
        _ => 'Estamos conferindo o CNPJ da sua oficina. Registrar OS, o Selo '
            'da oficina e os convites ao cliente abrem assim que a análise '
            'terminar. Até lá você consulta veículos e OS normalmente.',
      };

  /// Lê o campo do usuário gravado. Distingue chave ausente de chave com
  /// `null`, que querem dizer coisas diferentes — por isso não serve só olhar
  /// `user['workshop_status'] == null`.
  static WorkshopReviewStatus fromUser(Map<dynamic, dynamic>? user) {
    if (user == null || !user.containsKey('workshop_status')) {
      return WorkshopReviewStatus.unknown;
    }

    final raw = user['workshop_status'];
    if (raw == null) {
      return WorkshopReviewStatus.notRegistered;
    }

    return switch (raw.toString().trim().toLowerCase()) {
      'pending' => WorkshopReviewStatus.pending,
      'approved' => WorkshopReviewStatus.approved,
      'rejected' => WorkshopReviewStatus.rejected,
      // Situação que esta versão não conhece: não dá para afirmar que bloqueia
      // nem que libera, e o 403 reativo continua cobrindo.
      _ => WorkshopReviewStatus.unknown,
    };
  }
}
