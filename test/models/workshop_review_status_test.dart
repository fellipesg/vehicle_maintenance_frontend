import 'package:flutter_test/flutter_test.dart';
import 'package:vehicle_maintenance/models/workshop_review_status.dart';

void main() {
  group('fromUser', () {
    test('chave ausente é "não sei", não "sem oficina"', () {
      // Conta de oficina gravada antes de a API mandar o campo: fica em
      // SharedPreferences até o próximo /me. Afirmar qualquer coisa aqui
      // esconderia ações de uma oficina que escreve normalmente.
      expect(
        WorkshopReviewStatus.fromUser(const {
          'id': 7,
          'user_type': 'workshop',
          'workshop_id': 3,
        }),
        WorkshopReviewStatus.unknown,
      );
    });

    test('usuário nulo é "não sei"', () {
      expect(
        WorkshopReviewStatus.fromUser(null),
        WorkshopReviewStatus.unknown,
      );
    });

    test('chave presente com null é oficina ainda não cadastrada', () {
      expect(
        WorkshopReviewStatus.fromUser(const {'workshop_status': null}),
        WorkshopReviewStatus.notRegistered,
      );
    });

    test('lê os três valores do vocabulário do backend', () {
      expect(
        WorkshopReviewStatus.fromUser(const {'workshop_status': 'pending'}),
        WorkshopReviewStatus.pending,
      );
      expect(
        WorkshopReviewStatus.fromUser(const {'workshop_status': 'approved'}),
        WorkshopReviewStatus.approved,
      );
      expect(
        WorkshopReviewStatus.fromUser(const {'workshop_status': 'rejected'}),
        WorkshopReviewStatus.rejected,
      );
    });

    test('tolera espaço e caixa', () {
      expect(
        WorkshopReviewStatus.fromUser(const {'workshop_status': ' Pending '}),
        WorkshopReviewStatus.pending,
      );
    });

    test('situação que esta versão não conhece cai em "não sei"', () {
      expect(
        WorkshopReviewStatus.fromUser(const {'workshop_status': 'suspended'}),
        WorkshopReviewStatus.unknown,
      );
    });
  });

  group('blocksWrites', () {
    test('só em análise e recusada, que são o que o portão recusa', () {
      expect(WorkshopReviewStatus.pending.blocksWrites, isTrue);
      expect(WorkshopReviewStatus.rejected.blocksWrites, isTrue);
    });

    test('aprovada escreve', () {
      expect(WorkshopReviewStatus.approved.blocksWrites, isFalse);
    });

    test('sem oficina cadastrada escreve: o portão deixa passar', () {
      // EnsureWorkshopApproved libera a conta sem linha em `workshops` — não há
      // o que conferir. Tratar como análise mentiria sobre uma espera que não
      // existe, e o que falta é cadastrar a oficina no site.
      expect(WorkshopReviewStatus.notRegistered.blocksWrites, isFalse);
    });

    test('"não sei" não esconde nada; o 403 segue como última linha', () {
      expect(WorkshopReviewStatus.unknown.blocksWrites, isFalse);
    });
  });

  group('texto do aviso', () {
    test('recusada não diz que está em análise', () {
      expect(WorkshopReviewStatus.rejected.noticeTitle, 'Cadastro recusado');
      expect(
        WorkshopReviewStatus.rejected.noticeMessage,
        isNot(contains('análise')),
      );
    });

    test('em análise usa o mesmo título da web', () {
      expect(WorkshopReviewStatus.pending.noticeTitle, 'Oficina em análise');
      expect(
        WorkshopReviewStatus.pending.noticeMessage,
        contains('assim que a análise terminar'),
      );
    });
  });
}
