# Instalar o MDL no iPhone

## 1. Baixar o IPA
A cada push, o workflow **Verificar iOS** compila o app num Mac do GitHub e publica o arquivo
`MDL-Scarlet.ipa` e `MDL-sem-assinatura.ipa` na Release **ipa-latest**:

`https://github.com/ghost21312/-projeto-matador-de-loiras/releases/tag/ipa-latest`

(O repositório é privado: abra o link logado na sua conta do GitHub.)

O IPA sai **sem assinatura**. O iPhone só instala apps assinados, então é preciso assinar antes.
Isso é uma regra da Apple, não do projeto.

## 2. Scarlet (assinatura direto no iPhone) — recomendado para você
1. No iPhone, abra o link da Release acima no Safari e baixe **`MDL-Scarlet.ipa`**.
2. Compartilhe o arquivo com o Scarlet (ou importe pelo próprio Scarlet) e toque em instalar.
3. Se o iOS pedir, confie no certificado em **Ajustes → Geral → VPN e Gerenciamento de Dispositivos**
   e ative o **Modo de Desenvolvedor** em Ajustes → Privacidade e Segurança.

Essa versão **não tem extensões** (widgets, Live Activity da sessão de foco, tela de bloqueio
personalizada e monitor de Tempo de Uso). Elas dependem de App Groups e Family Controls, que o
certificado do Scarlet não fornece, e costumam impedir a instalação. Todo o resto do app funciona.

Cuidados com Scarlet:
- O certificado é de terceiros e a Apple revoga esses certificados de tempos em tempos. Quando isso
  acontece o app para de abrir até você reinstalar com um certificado novo.
- **Faça backup antes de reinstalar** (Configurações → Backup e restauração → exportar) e guarde o
  arquivo no app Arquivos. Dependendo de como o Scarlet reinstala (outro bundle ID, por exemplo), o
  app pode começar sem dados.
- Apple Saúde (peso) e o bloqueio de apps não funcionam com esse certificado. O app avisa em vez de
  fingir que funcionam.

## 3. Outras formas de assinar

| Caminho | Precisa de | Validade | Bloqueio de apps (Tempo de Uso) |
|---|---|---|---|
| **Sideloadly** (PC/Mac + cabo) | Apple ID gratuito | 7 dias, depois reinstala | Não |
| **AltStore** (PC/Mac na mesma rede) | Apple ID gratuito | 7 dias, renova sozinho | Não |
| **Xcode no Mac** | Apple ID gratuito ou pago | 7 dias (grátis) / 1 ano (pago) | Só com conta paga + entitlement Family Controls |
| Apple Developer Program (US$ 99/ano) | Conta paga | 1 ano | Sim, após a Apple liberar o Family Controls |

### Sideloadly (mais simples)
1. Instale o Sideloadly no computador e conecte o iPhone pelo cabo.
2. Arraste o `MDL-sem-assinatura.ipa`, informe seu Apple ID e clique **Start**.
3. No iPhone: **Ajustes → Geral → VPN e Gerenciamento de Dispositivos** → confie no seu Apple ID.
4. Ative o **Modo de Desenvolvedor** (Ajustes → Privacidade e Segurança) se o iOS pedir.

Se aparecer erro de *entitlement*, *App Group* ou limite de *App IDs*: nas opções avançadas
do Sideloadly ative a remoção das extensões do app (*app extensions*). O app principal funciona normalmente; você perde só
widgets, Live Activity e as extensões de bloqueio (que de qualquer forma exigem conta paga).

## 4. O que funciona com Apple ID gratuito
- Funciona: onboarding, Hoje, hábitos, contadores de água/café, agenda, notificações locais,
  evolução e avaliações, nutrição (incluindo código de barras), finanças, comunicação com gravação
  de áudio, autocuidado, fotos, backup, Face ID no diário privado, sessões de foco.
- Não funciona sem conta paga: bloqueio real de apps/sites (Family Controls), relatório de Tempo de
  Uso. O app mostra a limitação na aba Controle em vez de fingir que bloqueia.
- HealthKit e widgets podem falhar dependendo da ferramenta de assinatura; o restante do app não
  depende deles.

## 5. Seus dados
Ficam só no iPhone, em um arquivo JSON local protegido. Ao reinstalar pelo Sideloadly/AltStore
mantendo o mesmo Apple ID e bundle ID, os dados são preservados. Antes de trocar de método, use
**Configurações → Backup e restauração**.
