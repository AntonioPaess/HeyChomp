# A equipe que liga e conhece a sua voz: requisitos do back-end

Pedido do usuário por voz em 22/12/2026. São requisitos anotados, sem design aprovado nem código. Antes de implementar, fazer o design de cada parte.

**Objetivo:** o HeyChomp deve funcionar como a equipe de trabalho do usuário para tudo, com cada agente no seu papel. O Toni é o assistente pessoal.

## 1. Toni liga para o usuário

- **Lembrete por ligação:** "me liga às 15h para lembrar de X". Na hora marcada, o Toni liga e fala o lembrete.
- **Padrão: ligação pelo app.** Ligação telefônica de verdade é uma opção, não uma necessidade.
- **Quem liga é o Toni.** Os outros agentes não precisam ligar: quando algo importante der errado (um erro no trabalho da Ada, por exemplo), o aviso pode passar por ele.
- **Proposta, ainda sem aprovação:** filtro de urgência, horário de silêncio e limite de ligações por dia. Sem isso, a equipe vira fonte de interrupção.

## 2. Toni liga para outras pessoas

- **Exemplos:** reservar uma mesa num restaurante; ligar para alguém, dar um recado ou verificar algo.
- **Alternativa online:** quando houver reserva pela internet, usar esse caminho.
- **Linha própria do Toni,** configurada nos Ajustes ("um chip para ele").
- **Restrições de projeto:**
  - Um app de iPhone não consegue falar dentro de uma ligação comum da operadora. A linha teria de ser um número de um serviço de telefonia na nuvem, com servidor e custo por minuto.
  - A ligação segue a regra do motor para ações sem volta: o usuário aprova o contato, o objetivo e o que pode ser dito antes de o Toni ligar.
  - O Toni se apresenta como assistente de IA no começo da ligação. Falta conferir as leis e as regras de gravação de cada país.
- **Voz:** natural, sem som robótico, e com resposta rápida. No telefone, a demora pesa tanto quanto o timbre.

## 3. Conhecer a voz do usuário

- **No primeiro uso:** a pessoa lê três frases curtas, e o app aprende a reconhecê-la.
- **Uso:** responder só a ela e ignorar TV, música e outras pessoas.
- **O que guardar:** o perfil numérico da voz, e não as gravações.
- **Privacidade:** é dado biométrico. Pedir consentimento claro, guardar só no aparelho, permitir pular, refazer e apagar. Nunca enviar a um modelo de fora.
- **Limite:** reconhecer a voz não autoriza gastos nem ações sem volta, porque uma gravação pode enganar o sistema.
- **Referência:** o OpenUltron usa três frases e o modelo WeSpeaker ResNet34 (CC BY 4.0), localmente. Não copiar código. Falta testar um modelo nos aparelhos da Apple.

## 4. Peças que faltam

| Peça | Para quê | Onde roda |
|---|---|---|
| Agendador de tarefas dos agentes | Ligar na hora certa, com o app fechado | Aparelho; servidor para eventos remotos |
| Ligação pelo app (CallKit e, para eventos remotos, PushKit) | Tela de chamada no iPhone; conferir Watch e Mac | App e servidor de avisos |
| Conversa por voz nos dois sentidos, com interrupção | Falar durante a ligação | Voz ligada ao motor (plano 5) |
| Serviço de telefonia | Número do Toni e ligações para terceiros | Nuvem, pago |
| Perfil de voz | Responder só ao usuário | Aparelho |
| Regras de iniciativa | Quando um agente pode ligar sozinho | Motor (`ActionGate`) |

## 5. Ordem proposta

1. **Primeiro TestFlight, sem ligações:** driver do PCC, motor compilando no iPhone e no Watch, app do iPhone com dados reais, app do Watch, edição do Mac com sandbox, itens de privacidade da Apple e uma voz que possa ser publicada.
2. **Voz:** voz ligada ao motor e perfil de voz no primeiro uso.
3. **Toni liga pelo app**, começando pelos lembretes.
4. **Toni liga para terceiros**, com telefonia.
5. **Lógica própria de cada agente,** que pode andar em paralelo a partir do item 1.

## 6. Decisões em aberto

- Serviço de telefonia, custo por minuto e quem paga.
- Se o número vale só para ligações feitas pelo Toni ou se ele também atende.
- Se a ligação pode ser gravada ou transcrita, e por quanto tempo isso fica guardado.
