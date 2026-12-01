# Projeto Matador de Loiras
Aplicativo pessoal em português para iPhone, com SwiftUI, Swift Charts e notificações locais. A primeira versão requer iOS 17 ou superior. Consulte PROGRESS.md para cobertura e pendências.

## Abrir e instalar
1. Em um Mac com Xcode 16 ou posterior, abra MDL.xcodeproj e escolha o esquema MDL. Para testar sem assinatura, selecione um simulador de iPhone 14 Pro.
2. Para instalar no iPhone, conecte o aparelho, habilite Modo de Desenvolvedor e escolha o dispositivo no Xcode. Em Signing & Capabilities selecione sua equipe Apple e um bundle identifier exclusivo. Execute Product → Run.
3. Para exportar IPA, selecione um destino físico genérico, use Product → Archive e Distribute App no Organizer. Escolha a distribuição de teste compatível com a equipe. A distribuição Ad Hoc exige adesão ao Apple Developer Program, certificado e perfil que inclua o UDID do aparelho. Uma equipe pessoal pode testar pelo Xcode sob as limitações de provisionamento da Apple.
4. O target inicial usa notificações locais. Bloqueio por Screen Time exigiria a capacidade Family Controls, autorização individual e aprovação da Apple para distribuição no app e nas extensões correspondentes.

## Desenvolvimento com Claude ou outro editor
O projeto não depende de um gerador. Abra o repositório no editor, consulte PROGRESS.md e faça alterações em uma branch. Core contém regras Foundation compartilhadas com o pacote Swift; App contém telas e serviços iOS. Xcode sincroniza os dois grupos com as pastas. Os testes ficam em Tests. Execute `swift test` na raiz. O workflow ios.yml compila para simulador no macOS após um push, quando Actions estiver habilitado. O acesso do Claude ao repositório privado é concedido separadamente pelo titular.

## Dados e pontuação
O documento JSON local é versionado, escrito atomicamente com proteção completa de arquivo e exportável em Mais. O estado em memória é publicado após a gravação. O progresso diário pondera a fração de cada meta cumprida, limitada a 100%. A consistência soma pontos obtidos e possíveis durante a janela. Dias sem atividades têm peso zero. O café é contabilizado separadamente. Cada dia conserva o plano daquele período; um dia sem registro após o início permanece sem execuções. As seis notas usam avaliações pessoais semanais. A suavização de 70% da nota anterior e 30% da resposta é uma decisão de produto. O questionário do app é próprio e não tem validação clínica.
