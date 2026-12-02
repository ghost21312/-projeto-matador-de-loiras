# Entrega de notificações do Medellin

Aplique Backend/supabase.sql no projeto Supabase do aplicativo. Publique as funções social-push e web-push-link com verificação JWT do gateway desativada. A primeira exige o cabeçalho privado x-event-secret. A segunda só vincula uma inscrição com um código de uso único criado na sessão autenticada do app.

Gere um segredo aleatório para SOCIAL_PUSH_SECRET nas Edge Functions e guarde o mesmo valor no Vault como social_push_secret. Para Web Push, gere um par VAPID e configure VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY e VAPID_SUBJECT nas funções. Use um endereço mailto de contato ou a URL HTTPS do serviço no subject. Para APNs, configure APNS_KEY_ID, APNS_TEAM_ID e APNS_P8 da equipe que provisionou o app com push.

No iPhone, instale o site pela Tela de Início. No app, abra Diagnóstico de push, gere e copie o código. Cole no site instalado e permita notificações. Convites recebidos, respostas, cancelamentos, novos seguidores e estrelas geram eventos após a transação do banco. Um toque no aviso web abre a página do evento com o botão de acesso ao app. Os lembretes de agenda e encontros usam a central de notificações local do iOS.

Valide com duas contas, o app fechado e um convite futuro. Confira o destinatário, o texto e o identificador do convite na abertura. Aceite e verifique a resposta no aparelho de origem. Consulte as respostas de pg_net e os logs das Edge Functions para diagnosticar falhas de entrega.
