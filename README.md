# Projeto Matador de Loiras
Aplicativo pessoal em português para iPhone, com SwiftUI, Swift Charts e notificações locais. A primeira versão requer iOS 17 ou superior. Consulte PROGRESS.md para cobertura e pendências.

## Abrir e instalar
Guia rápido para instalar o IPA gerado pelo CI: [INSTALAR.md](INSTALAR.md).

1. Em um Mac com Xcode 16 ou posterior, abra MDL.xcodeproj e escolha o esquema MDL. Para testar sem assinatura, selecione um simulador de iPhone 14 Pro.
2. Para instalar no iPhone, conecte o aparelho, habilite Modo de Desenvolvedor e escolha o dispositivo no Xcode. Em Signing & Capabilities selecione sua equipe Apple e um bundle identifier exclusivo. Execute Product → Run.
3. Para exportar IPA, selecione um destino físico genérico, use Product → Archive e Distribute App no Organizer. Escolha a distribuição de teste compatível com a equipe. A distribuição Ad Hoc exige adesão ao Apple Developer Program, certificado e perfil que inclua o UDID do aparelho. Uma equipe pessoal pode testar pelo Xcode sob as limitações de provisionamento da Apple.
4. O target inicial usa notificações locais. Bloqueio por Screen Time exigiria a capacidade Family Controls, autorização individual e aprovação da Apple para distribuição no app e nas extensões correspondentes.

## Desenvolvimento com Claude ou outro editor
O projeto não depende de um gerador. Abra o repositório no editor, consulte PROGRESS.md e faça alterações em uma branch. Core contém regras Foundation compartilhadas com o pacote Swift; App contém telas e serviços iOS. Xcode sincroniza os dois grupos com as pastas. Os testes ficam em Tests. Execute `swift test` na raiz. O workflow ios.yml compila para simulador no macOS após um push, quando Actions estiver habilitado. O acesso do Claude ao repositório privado é concedido separadamente pelo titular.

## Dados e pontuação
O documento JSON local é versionado, escrito atomicamente com proteção completa de arquivo e exportável em Mais. O estado em memória é publicado após a gravação. O progresso diário pondera a fração de cada meta cumprida, limitada a 100%. A consistência soma pontos obtidos e possíveis durante a janela. Dias sem atividades têm peso zero. O café é contabilizado separadamente. Cada dia conserva o plano daquele período; um dia sem registro após o início permanece sem execuções. As seis notas usam avaliações pessoais semanais. A suavização de 70% da nota anterior e 30% da resposta é uma decisão de produto. O questionário do app é próprio e não tem validação clínica.

## Recursos opcionais e assinatura
A versão atual inclui targets de widgets, monitor Device Activity, relatório e duas extensões de shield. Para instalar a edição completa, configure a equipe em **todos os targets**, registre identificadores próprios e habilite App Groups, HealthKit e Family Controls conforme os arquivos de Signing. O app, o monitor e os widgets devem usar o mesmo grupo. Troque `group.br.personal.mdl` em Shared, Monitor e Signing pelo grupo registrado. Ajuste o prefixo dos bundle IDs das extensões junto com o do app. Para distribuição, peça a autorização Family Controls para o app e as extensões que usam a capacidade. Entitlements de desenvolvimento e de distribuição têm requisitos diferentes. [Documentação Apple](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement)

O fluxo de CI usa Xcode 16 para exercitar o simulador e Xcode 26.3 em macOS 15 para o archive de dispositivo. AlarmKit requer iOS 26 e um SDK que importe AlarmKit. O artefato MDL-iPhone-sem-assinatura precisa de assinatura válida para instalação. Trocar apenas o nome de um IPA ou assinar sem os entitlements pode inutilizar as extensões.

## Registrar experiência
O relato pode ser salvo localmente. A análise usa o servidor pessoal em Backend/server.py, com Python 3 e SQLite. Configure OPENAI_API_KEY e um MDL_ACCESS_TOKEN aleatório de pelo menos 32 caracteres como segredos do servidor; defina OPENAI_MODEL conforme sua conta. Inicie `python3 Backend/server.py` atrás de proxy HTTPS com limite de corpo e timeout. O processo escuta em loopback, porta 8080 por padrão. No iPhone, informe a URL HTTPS e o token pessoal. O token é guardado no Keychain vinculado ao endereço. Cada envio requer confirmação, a cota é de 20 tentativas por dia, e a análise é revisada antes de salvar. Não há serviço de IA hospedado incluído nesta entrega.

## Fontes e decisões
- As seis áreas usam como referência conceitual os cinco domínios do Flourishing Index e a dimensão financeira adicional do Secure Flourish Index. As perguntas e a suavização deste aplicativo são decisões de produto. [Human Flourishing Program](https://hfh.fas.harvard.edu/measuring-flourishing)
- Consultas de rótulos usam leitura de produto por código na API v2 do Open Food Facts, atribuição ODbL, identificação do cliente e cache local. A busca por nome consulta o histórico do próprio usuário. A disponibilidade depende de cobertura por produto; confira o rótulo original. [API e limites por endpoint](https://openfoodfacts.github.io/openfoodfacts-server/api/)
- O USDA exige chave de API; não há chave embutida no app. A TBCA oferece consulta brasileira, e a autorização de redistribuição em um aplicativo precisa ser verificada antes de incorporar sua base. [USDA](https://fdc.nal.usda.gov/api-guide) · [TBCA](https://www.tbca.net.br/)
