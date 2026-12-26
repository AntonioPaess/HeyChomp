# Função que revoga o login com a Apple

Usada só quando a pessoa apaga a conta. Recebe o código que a Apple acabou de dar ao app, troca por um token e revoga. Não tem banco, não guarda nada e não registra código nem token. **Ainda não foi publicada.**

## Contrato

`POST` com `{"client": "<bundle id>", "code": "<código>"}`. Só `204` quer dizer revogado.

| Resposta | Motivo |
|---|---|
| 400 `invalid_request` ou `invalid_code` | Pedido malformado, ou código vencido (5 minutos) ou já usado |
| 403 `unknown_client` | App fora de `APPLE_CLIENT_IDS` |
| 500 `not_configured` | Falta variável |
| 502 `apple_unavailable` | A Apple recusou ou não respondeu |

Em qualquer erro, o app apaga os dados do mesmo jeito e ensina a remover o login nos Ajustes.

## Para ligar

O botão da Apple aparece desde a 150 (passos 1, 5 e a primeira metade do 2 feitos). Sem o endereço, apagar a conta apaga os dados e ensina a remover o login nos Ajustes. Faltam a chave, a publicação e o endereço, obrigatórios antes de outra pessoa usar o app.

1. Decidir se Mac e iPhone usam o mesmo bundle ID.
2. No portal da Apple, ligar Sign in with Apple nos App IDs e criar a chave `.p8`.
3. Publicar `index.js` num serviço que aceite o padrão Web `export default { fetch }` e Node 20 ou mais novo, com estas variáveis secretas:
   - `APPLE_TEAM_ID`, `APPLE_KEY_ID`
   - `APPLE_PRIVATE_KEY`: conteúdo do `.p8`, com quebras de linha ou `\n`. Nunca no repositório.
   - `APPLE_CLIENT_IDS`: bundle IDs aceitos, separados por vírgula
4. Pôr no serviço um limite de pedidos por endereço IP e desligar o registro do corpo dos pedidos.
5. No Xcode, adicionar a capacidade Sign in with Apple ao alvo.
6. Preencher `revocationAddress` em `HeyChomp/Shared/Services/Account/AppleSignIn.swift`.
7. Num aparelho, entrar, apagar a conta e conferir que o HeyChomp sumiu de Ajustes › seu nome › Iniciar sessão com a Apple.

No Mac, a versão distribuída fora da App Store não pode ter essa capacidade, então o app não oferece conta nela mesmo com o endereço preenchido.

## Testes

`node --test` nesta pasta. A chave é criada na hora e a Apple é simulada.
