# MDL — passagem de trabalho (para Codex ou outro agente)

Leia também: `PROGRESS.md`, `COMPETICAO.md`, `INSTALAR.md`, `ROTEIRO-DE-TESTE.md`, `THIRD_PARTY.md`.

## ⚠️ Bloqueio atual: minutos do GitHub Actions
Os jobs pararam de iniciar: "recent account payments have failed or your spending limit needs to be increased".
O runner macOS consome 10× os minutos da cota gratuita de repositório privado. Sem resolver, nada compila.
Soluções: (a) tornar `-projeto-matador-de-loiras` público (Actions é gratuito em repositório público, inclusive macOS);
ou (b) em github.com/settings/billing, ajustar o pagamento ou o limite de gastos; ou (c) compilar num Mac com Xcode.
O run 44 (commit `0fa61c6`, versão 1.0.4) passou em testes e build, mas a etapa que gera a Release `ipa-latest`
não chegou a rodar. Depois de liberar, rode de novo os jobs que falharam desse run (ou faça um commit novo) e publique a 1.0.4.

## 🔒 Lembrete do dono
O repositório `-projeto-matador-de-loiras` pode ficar **público só enquanto estiver em desenvolvimento** (para o
GitHub Actions rodar de graça). **Ao terminar a rodada de trabalho, lembre o dono de voltar para privado**:
github.com/ghost21312/-projeto-matador-de-loiras/settings → Danger Zone → Change visibility → Private.
O `mdl-updates` continua público (o app precisa ler as atualizações por ele).
Nunca coloque chaves, tokens ou dados pessoais em arquivos do repositório.

## Onde está o código
- Repositório: `ghost21312/-projeto-matador-de-loiras`, branch de trabalho `claude/intelligent-brahmagupta-78gld5`
  (a `main` está mais antiga; só atualizar a `main` se o dono pedir).
- App iOS em SwiftUI (iOS 17+, Swift 5). `Core/` = lógica pura (compila também no pacote Swift e tem testes em `Tests/`).
  `App/` = telas e serviços. `UITests/DailyFlow.swift` = teste de interface do fluxo inteiro.
- Não há Mac no ambiente: **tudo é compilado e testado no GitHub Actions** (`.github/workflows/ios.yml`, runner macOS):
  `swift test` → UI test no simulador iPhone 14 Pro → capturas → archive para iPhone → IPA sem assinatura.
  Os logs do job imprimem as capturas em base64 (`MDL_CAPTURE_n`); as folhas de 6 telas em PNG vão para a Release `telas`.
  O IPA vai para a Release `ipa-latest` (`MDL-Scarlet.ipa` = sem extensões, para o Scarlet).

## Infra já configurada
- **Atualização dentro do app**: repositório público `ghost21312/mdl-updates`.
  - `version.json` (build, version, ipa, notes, mandatory) e `ipa/MDL-<versão>-<build>.ipa`.
  - `config.json`: `supabaseURL`, `supabaseKey` (chave pública), `aiProxy: true`, `aiModel` opcional, `notice`, `disabled`.
  - O app compara `CFBundleVersion` (= `github.run_number` no archive) com `build` e mostra um card central com fundo
    desfocado, só com "Atualizar" → baixa com barra de progresso → Compartilhar → Scarlet.
  - Publicar: baixar `MDL-Scarlet.ipa` da Release `ipa-latest` do run aprovado, copiar para `mdl-updates/ipa/`,
    gerar `version.json` com `Scripts/manifest.py` (MESSAGE/VERSION/BUILD) e dar push na `main` do mdl-updates.
    O CI faz isso sozinho se existir o segredo `UPDATES_TOKEN` (ainda não criado).
- **Supabase** (projeto `owlcyhopdifljtlybucw`, região sa-east-1): esquema em `Backend/supabase.sql` (já aplicado),
  login anônimo ativado, bucket privado `feed`, função `gemini` (`Backend/functions/gemini/index.ts`, já publicada)
  com o segredo `GEMINI_API_KEY` e limite de 60 usos/dia por pessoa (`ai_take_quota`).
  O projeto também tem tabelas antigas do dono (`transactions`, `n8n_chat_histories`): não mexer.
- **Assinatura**: o dono usa Scarlet (sem iCloud, App Groups, Family Controls ou HealthKit de verdade).

## Versões
- 1.0.2 (build 39) e 1.0.3 (build 42) publicadas; a 1.0.3 é a atual em `version.json`.
- **1.0.4** (commit "MDL 1.0.4": mapa muscular anatômico, excluir treino, pergunta de treino curto) compilou para iPhone;
  confirmar o job `build` do run 43 e então **publicar** (passos acima). Não publicar build que falhou.
- A 1.0.1 (build 36) foi retirada: ela fechava ao mostrar o aviso de atualização.

## Funcionalidades prontas
Onboarding conversacional (nome → IA → corpo → atividade → objetivo → TMB/TDEE/macros → divisão de treino → dias →
sono → refeições → **conversa estilo WhatsApp da rotina** (`App/RoutineChat.swift`) → notas → 5 fotos → permissões → plano);
Hoje com pontos 0–100 (`Core/DailyScore.swift`), horário rígido com bloqueio; Agenda (dia/semana/mês, alarme por atividade
via AlarmKit, envio ao app Calendário); Treino estilo Hevy (876 exercícios do free-exercise-db, ABC/PPL/Upper-Lower,
treino ao vivo, descanso, kcal pelo Compendium 2024, mapa muscular anatômico `App/BodyMap.json`); Nutrição; Grupo
(ranking diário/semanal, vitórias, feed com fotos); notificações em janela móvel (limite de 64 do iOS) com Feito/Adiar;
fotos obrigatórias a cada 15 dias; bloqueio por Face ID; IA via servidor (sem chave no aparelho).

## O que falta (em ordem)
1. **Publicar a 1.0.4** quando o CI estiver verde.
2. **Busca de alimentos estilo iFood** (pedido do dono): uma barra só; digitar "arroz", "café com leite"… e aparecer o
   alimento com kcal e macros; escolher quantidade em g/ml **ou medida caseira** (colher, xícara, unidade) e os valores
   recalcularem. Plano:
   - Base: **TACO 4ª ed. (NEPA/UNICAMP, 2011)**, reprodução permitida citando a fonte, mais as **medidas caseiras do IBGE
     (POF 2008-2009)**. Ambas estão embutidas no pacote npm `taco-br-mcp` (MIT), em `dist/server.js`, como
     `var foods_default = {…}` e `var household_default = {…}`.
   - ✅ `App/Foods.json` já gerado (597 alimentos, 204 com medidas caseiras), por `Scripts/extract_taco.js`.
     Formato: `{id, n (nome), c (categoria), k (kcal), p (proteína), cb (carboidrato), f (gordura), fb (fibra), m:[{n (medida), g (gramas)}]}`,
     valores por 100 g. Alguns itens vêm com `k: null` (sem análise na TACO): esconda-os da busca. Fontes já em `THIRD_PARTY.md`.
   - Na tela de adicionar refeição (`App/MealEditor.swift` e `App/FoodLookup.swift`), trocar os campos por: barra de
     busca (TACO local + Open Food Facts online para produtos de marca) → lista com kcal por porção → seletor de
     quantidade (g/ml ou medida caseira) com macros recalculados ao vivo → Adicionar. Manter o código de barras e o
     cadastro manual como opção secundária.
3. **Logo do leão** como ícone (o dono vai mandar o arquivo; tirar a borda preta; 1024×1024 em
   `App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`).
4. Segredo `UPDATES_TOKEN` (token com Contents read/write em `mdl-updates`) para publicar sozinho.
5. Testes no aparelho com `ROTEIRO-DE-TESTE.md`: câmera, Face ID, AlarmKit, ações das notificações, Calendário,
   IA real, Grupo com o Theo, card de atualização.
6. Pedidos antigos ainda não feitos: comentários e curtidas no feed, perfil do amigo, Live Activity do treino,
   recursos financeiros e de comunicação mais completos (ver o prompt original em `PROGRESS.md`).

## Armadilhas já encontradas
- Overlays e sheets no nível do `App` não herdam `environmentObject` aplicado antes: passe explicitamente
  (foi o que fez a 1.0.1 fechar sozinha).
- No SwiftUI, uma view com opacidade 0 não recebe toque: animação de entrada nunca pode deixar a view presa em 0
  (`Stagger` usa mínimo 0,02).
- O Xcode não aceita dois arquivos com o mesmo nome em pastas diferentes (`Core/Training.swift` × `App/TrainingView.swift`).
- Em testes, uma função chamada `entry` colide com o tipo `entry` do Darwin.
- No `UITests`, aguardar cerca de 1,5 s depois do onboarding antes de tocar (transição para as abas); na conversa, use `say()`.
- Mudanças no modelo `Database` devem ser opcionais (o JSON salvo dos usuários precisa continuar decodificando).
- Todo commit vai para o CI. Para conferir as telas, olhe a Release `telas` (folhas PNG) ou os logs `MDL_CAPTURE_`.
