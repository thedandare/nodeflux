/// Identidade global do aluno, espelhando o `AlunoController.userId` do
/// Fibo principal: é a variável que o sistema inteiro consulta para saber
/// de quem são os dados.
///
/// Por enquanto é um e-mail fake, para o mapa já gravar no Firestore no
/// formato de produção — documento `usuarios/{userId}` — antes de a
/// autenticação real entrar. Quando ela entrar, quem faz login sobrescreve
/// este valor e o resto do código não muda.
class AlunoController {
  AlunoController._();

  static String userId = 'aluno.teste@fibo.local';
}
