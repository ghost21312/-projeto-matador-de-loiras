# Modo Competição (Liga) — desenho

Grupo de até ~6 pessoas (pensado para 4). **Cada pessoa monta o próprio plano** com as tarefas e
metas da sua vida; o sistema converte tudo numa escala comum para o ranking ser justo.

Estado: o **motor de pontuação** está implementado e testado (`Core/League.swift`,
`Tests/LeagueTests.swift`). Telas, servidor e convites ainda não.

## 1. A ideia central: pontos = quanto do seu próprio plano você cumpriu, com piso e equilíbrio
Comparar "academia" de um com "estudo" de outro direto é impossível. Então cada tarefa vira **carga**
(esforço), e o placar mede **quanto da sua carga planejada você entregou** — com duas travas:

1. **Piso de carga (referência = 1000 por semana).** Quem planeja pouco não consegue 1000.
   Plano com metade da referência tem teto de 500 pontos, mesmo cumprindo tudo.
2. **Equilíbrio entre áreas.** Uma área conta no máximo 40% da referência. Para chegar a 1000 é
   preciso ter carga em pelo menos 3 áreas (corpo, mente, trabalho, social, cuidado).

Fórmula semanal (máximo 1000):

```
carga da tarefa   = minutos por unidade × intensidade da área × meta semanal
planejado_área    = min(soma das cargas da área, 400)
feito_área        = carga cumprida da área × (planejado_área / carga total da área)
pontos            = 1000 × Σ feito_área / max(Σ planejado_área, 1000)
```

Intensidade: corpo 1,5 · social 1,25 · mente 1,0 · trabalho 1,0 · cuidado 0,5.
Exemplos de unidade: 1 treino = 90 min; 1 página = 2 min; 1 hora de trabalho = 60 min.

### Simulação com perfis bem diferentes
| Perfil | Teto | Cumpriu 100% | 80% | 50% |
|---|---|---|---|---|
| Você (empresa, academia, comunicação) | 1000 | 1000 | 784 | 494 |
| CLT 8h (corrida, leitura, inglês) | 1000 | 1000 | 765 | 529 |
| Universitário (estudo, academia, água) | 896 | 896 | 707 | 434 |
| "Esperto" (água, cama, 1 página) | 46 | 46 | 38 | 24 |
| Exagerado (planeja o dobro de tudo) | 1000 | 1000 | 829 | 536 |

Leitura: vidas diferentes, mesmo teto, desde que o plano seja sério e equilibrado. Metas fáceis não
competem. Planejar demais não ajuda: você só recebe pelo que entrega em relação ao que prometeu.
O universitário vê no app "seu teto é 896 — falta carga em social/cuidado".

### Regras do placar
- Rodada semanal: segunda 00:00 → domingo 23:59, fuso de Brasília para todos.
- Só conta tarefa planejada; o que passar da meta não soma.
- Cada registro mostra quanto valeu na hora ("Academia +77").
- O plano trava na segunda. Mudanças valem na semana seguinte.

## 2. Contra trapaça
1. **Aprovação do plano.** Plano novo ou alterado precisa do OK de pelo menos 1 pessoa do grupo.
   Ajuda a pegar "1 página = 120 minutos". O motor também limita: no máximo 180 min por unidade e
   500 unidades por semana.
2. **Prazo.** O registro de um dia vale até 12:00 do dia seguinte, pelo horário do servidor.
3. **Feed do grupo.** Todo registro, desfazer e mudança aparece para todos. Desfazer é um evento
   novo; nada some.
4. **Contestação.** Qualquer um contesta em até 24 h. Quem foi contestado pode mandar foto. Os outros
   membros votam e, com maioria, o registro é anulado.
5. **Coringa.** 1 por semana para doença ou imprevisto (a implementar).

Limite honesto: com o certificado do Scarlet não dá para verificar treino ou tempo de tela
automaticamente. A base é transparência + aprovação + contestação.

## 3. Camada de jogo
- **Ranking da semana** com pódio (ouro/prata/bronze). Empate divide a posição (1, 1, 3).
- **XP e nível:** XP = soma dos pontos semanais; nível n começa em 250·(n−1)² XP (cresce cada vez
  mais devagar). Nível nunca cai.
- **Temporada de 90 dias:** soma das rodadas, vitórias semanais e campeão da temporada.
- **Sequência:** dias seguidos cumprindo ≥ 80% do que estava planejado para o dia.
- **Medalhas:** semana perfeita (1000), maior evolução em relação à semana anterior, 4 semanas
  sem usar coringa.
- Sem humilhação: o último lugar vê só a própria evolução em destaque.

## 4. Privacidade
Entra só o plano da Liga. Nunca vão para o grupo: diário privado, autocontrole, finanças, fotos de
corpo, notas de 0 a 10 das áreas da vida (são autoavaliação e virariam incentivo para mentir).

## 5. Placar sempre igual para todos
- O servidor guarda **eventos** (registrou, desfez, contestação aceita, plano aprovado), nunca o
  número final. O placar é recalculado pelo mesmo motor em todos os aparelhos.
- Motor sem relógio e sem rede: `pontos = f(regras, plano, eventos)`.
- Testes já escritos: plano equilibrado = 1000; metas fáceis < 60; uma área só = 400; planejar o
  dobro não ajuda; excesso não conta; prazo exato (12:00 de Brasília = 15:00 UTC); fora da semana,
  anulados e de outra pessoa não contam; desfazer; limites de estimativa; 300 semanas aleatórias
  verificando 0–1000, que registrar nunca reduz pontos e que a ordem dos eventos não muda nada;
  ranking com empate; níveis.
- Cada rodada grava `rules.version`. Correção no motor vale a partir da próxima rodada.

## 6. Infraestrutura
- O certificado do Scarlet não inclui iCloud, então nada de CloudKit nem "Entrar com Apple".
- **Supabase** (Postgres + login por código no e-mail + tempo real + regras por linha). O plano grátis
  serve para um grupo pequeno. Ele pausa com uma semana sem uso, e o uso diário evita isso.
- Tabelas: `groups`, `members`, `plans` (por semana, com aprovação), `events`, `disputes`, `votes`.
  Regra de acesso: cada um só escreve os próprios eventos e lê os do seu grupo.
- Offline: registros entram numa fila e sobem depois; o servidor carimba o horário de chegada.
  Registro feito offline e enviado depois do prazo não conta (o aviso aparece no app).
- No IPA vai só a chave pública (anon) do Supabase.

## 7. Telas
- Card no topo de Hoje: posição, pontos e "faltam 2 dias".
- Aba **Liga**: ranking, pontos por pessoa, feed, contestação, seu plano com o teto, nível e XP.
- Editor de plano: escolher tarefa do catálogo ou criar; o app mostra a carga e o teto ao vivo.
- Convite por código; entra quem tiver o código, com aprovação do criador.

## 8. Etapas
1. ✅ Motor de pontuação e testes.
2. Supabase: tabelas, regras de acesso, convites, sincronização.
3. Editor de plano, aba Liga e card em Hoje.
4. Contestação com votação, coringa, medalhas e temporada.

## 9. Decisões pendentes
- Valores finais: referência 1000, teto de 40% por área, intensidades. Dá para mudar só nas regras.
- Prêmio ou aposta combinada fora do app (o app só mostra o placar).
- Aba Liga no lugar de Controle (Controle iria para Configurações).
- Todos usam iPhone com Scarlet? (Para Android seria outro app.)

## Referências
- Competição do Apple Watch: 7 dias, até 600 pontos por dia, pontos por % dos anéis — e a falha de
  quem baixa a própria meta ([MacRumors](https://www.macrumors.com/how-to/start-an-activity-competition-in-watchos-5/),
  [Tom's Guide](https://www.tomsguide.com/news/apple-watch-activity-challenge-flaw)).
- Desafios do Habitify: [blog](https://habitify.me/blog/join-a-habitify-challenge).
- Supabase, pausa do plano grátis: [docs](https://supabase.com/docs/guides/platform/free-project-pausing).

## Regras v2 (1.0.10)
- Cada meta tem peso pelo tipo: treino/corrida/abdômen 3; acordar, sono, alimentação, trabalho e estudo 2; água 1,5; autocuidado (pele, cabelo, higiene) 0,5; outras 1 (vezes o peso escolhido no hábito).
- Plano mínimo de 20 pesos: quem tem poucas metas não chega a 100 marcando duas coisas.
- Cada card em Hoje mostra quanto vale ("vale N pts").
- Os pontos de hoje e dos dois dias anteriores são recalculados e reenviados ao grupo ao abrir a versão nova.
