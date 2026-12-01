# Modo Competição — proposta

Objetivo: duas pessoas (você e um amigo) competem por consistência em hábitos combinados. O placar
precisa ser **justo, determinístico e difícil de burlar**. Isto é desenho, ainda não implementado.

## 1. O que entra e o que não entra
- **Entra**: só hábitos combinados entre os dois para a competição (ex.: Academia, Leitura, Sono no
  horário, Trabalho focado, Comunicação, Água, limite de café).
- **Nunca entra**: diário privado, autocontrole/NoFap, finanças, fotos, notas das áreas da vida.
  As notas de 0 a 10 são autoavaliação e não podem virar pontos — seria incentivo para mentir.
- Cada um continua usando o app normalmente; a competição é uma camada por cima.

## 2. Pontuação (proposta "1.000 por semana")
Inspirada nas competições do Apple Watch (7 dias, teto diário, pontos proporcionais à meta), mas com
**cotas semanais** em vez de metas diárias, para dias de descanso não distorcerem nada.

- Rodada = 1 semana (segunda 00:00 → domingo 23:59, fuso fixo America/Sao_Paulo para os dois).
- Cada hábito competitivo tem **cota semanal** e **peso**. Pesos somam 1.000.
  Ex.: Academia 4 sessões (250) · Leitura 70 páginas (200) · Sono no horário 7 noites (150) ·
  Trabalho focado 15 h (200) · Comunicação 5 sessões (100) · Café ≤ limite 7 dias (100).
- Pontos do hábito = `peso × min(1, feito / cota)`, arredondado só no total final.
- **Sem bônus por passar da cota**: exagerar num hábito fácil não compensa outro abandonado.
- Hábitos de limite (café, tempo de tela): cada dia dentro do limite conta 1/7 da cota. Passar do
  limite zera aquele dia, sem pontos negativos.
- Máximo semanal: 1.000 para os dois, sempre. Quem fizer mais pontos vence a rodada.
- Temporada de 90 dias: soma das rodadas + número de rodadas vencidas. Desempate: maior número de
  dias com todos os hábitos do dia concluídos.

### Por que cota semanal
Com meta diária, quem "planeja" menos dias ganha os mesmos 100%. Com cota semanal o total exigido é
fixo; você só escolhe *quando* faz.

## 3. Regras contra trapaça
1. **Cotas iguais ou aprovadas pelo outro.** Podem ser diferentes entre vocês (ex.: níveis de
   leitura), mas toda mudança precisa de aprovação do adversário e só vale **na semana seguinte**.
   Durante a rodada, as regras ficam travadas.
2. **Prazo de registro.** Registros do dia fecham às 12:00 do dia seguinte. Depois disso o dia fica
   bloqueado. O horário que vale é o do servidor, não o do celular (mudar o relógio não adianta).
3. **Tudo é visível.** Feed com cada registro, edição e exclusão ("Fulano desfez Academia às 23:58").
   Nada é apagado de verdade; desfazer cria um evento novo.
4. **Prova opcional e contestação.** Foto no registro (página do livro, academia). O adversário pode
   contestar um registro em até 24 h; contestado e sem prova = não conta. Fotos ficam só na
   competição e somem ao fim da temporada.
5. **Coringa.** 1 por rodada para dia doente/imprevisto: o dia conta como cota proporcional cumprida,
   limitado a 1/7. Substitui o "modo reduzido", que na competição não muda pontos.
6. **Versão das regras.** Cada rodada grava a versão do motor de pontuação. Correção de bug nunca
   recalcula rodadas fechadas; vale a partir da próxima.

Limite honesto: entre amigos, a base é a confiança + transparência. Verificação automática (treino
pelo Apple Saúde, tempo de tela) não está disponível com o certificado do Scarlet.

## 4. Placar "perfeito": como garantir
- Os pontos não são guardados como número; o servidor guarda **eventos** (registrei, desfiz,
  contestei, aprovei regra). O placar é sempre **recalculado** a partir deles.
- Motor de pontuação = função pura em `Core` (Swift), sem relógio nem rede dentro dela:
  `placar = f(regras da rodada, eventos, fuso)`. Os dois celulares calculam a mesma coisa a partir
  dos mesmos eventos; o servidor confere com a mesma fórmula.
- Testes: casos-ouro (semanas reais anotadas com o resultado esperado), testes de propriedade
  (nunca passa de 1.000; adicionar registro nunca diminui pontos; ordem dos eventos não muda o
  resultado; virada de dia e horário de verão), e testes de prazo/contestação/coringa.
- Arredondamento só no total, com valores inteiros (pontos × 1.000) internamente, para não haver
  diferença de 1 ponto entre aparelhos.

## 5. Infraestrutura
- O certificado do Scarlet não traz iCloud, então CloudKit e "Entrar com Apple" ficam de fora.
- Recomendado: **Supabase** (Postgres + login por código no e-mail + tempo real + regras de acesso
  por linha). Plano grátis basta para 2 pessoas. Projeto grátis pausa após uma semana sem uso, o que
  não acontece com uso diário; dá para reativar.
- Regras de acesso: cada um só escreve os próprios eventos e só lê os eventos da competição de que
  participa. A chave embutida no app é a pública (anon); nada privado vai no IPA.
- Funciona offline: registros ficam na fila e sobem quando houver internet; o prazo é julgado pelo
  horário em que o registro foi feito, até o limite das 12:00 do dia seguinte.

## 6. Telas
- Card de placar no topo de Hoje: "Você 640 × 590 Amigo · faltam 2 dias".
- Aba **Placar**: rodada atual por hábito (barras lado a lado), feed, contestação, histórico de
  rodadas e temporada. Para caber nas 5 abas, Controle iria para dentro de Configurações.
- Convite por código de 6 dígitos; regras propostas por um e aceitas pelo outro.
- Notificações: "Rodada fecha em 3 h", resultado da semana, contestação recebida.

## 7. Etapas
1. Motor de pontuação + testes em `Core` (dá para validar sem servidor).
2. Supabase: tabelas, regras de acesso, convite, sincronização de eventos.
3. Telas de placar, feed e regras.
4. Prova por foto, contestação e temporada de 90 dias.

## 8. Decisões pendentes
- Quais hábitos entram e com quais cotas/pesos.
- Cotas iguais para os dois ou individuais aprovadas.
- Haverá aposta/prêmio combinado fora do app (o app só mostra o placar).
- Aba Placar no lugar de Controle (Controle vai para Configurações)?
- O amigo também usa iPhone com Scarlet?

## Referências
- Competições do Apple Watch: 7 dias, até 600 pontos por dia, 1 ponto por % dos anéis
  ([MacRumors](https://www.macrumors.com/how-to/start-an-activity-competition-in-watchos-5/),
  [Tom's Guide sobre a falha de metas pessoais](https://www.tomsguide.com/news/apple-watch-activity-challenge-flaw)).
  A falha conhecida: quem baixa a própria meta ganha pontos mais fácil — por isso aqui as cotas
  travam e mudanças precisam de aprovação.
- Desafios do Habitify (eliminação por faltas seguidas):
  [blog](https://habitify.me/blog/join-a-habitify-challenge).
- Supabase, pausa do plano grátis: [docs](https://supabase.com/docs/guides/platform/free-project-pausing).
