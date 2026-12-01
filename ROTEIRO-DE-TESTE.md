# Roteiro de teste no iPhone — MDL 1.0.1

O CI já testa no simulador do iPhone 14 Pro: o onboarding inteiro, o registro de hábito, a persistência
depois de fechar o app, o treino (iniciar, marcar série, finalizar) e a navegação entre as abas.
O que está abaixo só dá para testar no aparelho. Marque ✅ ou ❌ e me mande print de cada ❌.

## 0. Antes
- [ ] O repositório `ghost21312/mdl-updates` está **público** (Settings → Danger Zone → Change visibility).
- [ ] Você está com a versão anterior instalada (a que tem o card de atualização).

## 1. Atualização pelo próprio app
1. Abra o app. Em até alguns segundos deve aparecer o card **Atualização disponível · 1.0.1** no topo de Hoje.
   - [ ] O card aparece com a lista do que mudou.
2. Toque em **Atualizar**.
   - [ ] Abre o Scarlet direto **ou** o Safari baixa `MDL-1.0.1-….ipa`.
   - Se abrir o Safari: toque no download → Compartilhar → **Scarlet** → Instalar.
3. Abra o app de novo.
   - [ ] Ele começa na configuração nova (“Olá! É bom te ver aqui.”). Isso é esperado: a configuração
     antiga foi guardada como cópia (`mdl-v1-antes-da-1.0.1.json`) e o app recomeça do zero.
4. A partir da 1.0.1, o card abre **na frente da tela** com a barra de download.
   - [ ] (Na próxima atualização) a barra enche até 100% e aparece **Instalar no Scarlet**.

## 2. Configuração (onboarding)
- [ ] Nome → Confirmar: a tela desliza para a esquerda.
- [ ] IA: cole sua chave do Gemini (aistudio.google.com/apikey) e toque em Ativar IA.
- [ ] Corpo, atividade e objetivo → a tela de números mostra TMB, gasto total e meta subindo animados.
- [ ] Treino: escolha uma divisão (ou “Configurar treino depois”).
- [ ] Trabalho: “Sim”, escreva como é seu trabalho e toque em **Organizar com IA**.
      Os horários e a meta devem aparecer preenchidos em cards editáveis.
- [ ] Fim de semana, relações e finanças: teste chips e texto.
- [ ] Fotos: as 5 poses pela **câmera** (traseira e frontal) e pela galeria.
- [ ] Permissões: toque em **Ativar** em Notificações, Alarmes, Calendário, Câmera, Microfone e Face ID.
      Cada uma deve abrir o alerta do próprio iPhone. Apple Saúde pode aparecer como indisponível.
- [ ] Plano final: confira a agenda de segunda e toque em Começar a usar.

## 3. Notificações e alarme (tela bloqueada)
- [ ] Configurações → Notificações e alarmes → **Enviar notificação de teste**, bloqueie a tela:
      deve chegar em 5 s.
- [ ] Crie na Agenda uma atividade para daqui a 15 min com “Lembrar atividade”. Com a tela bloqueada
      chegam **“Daqui a 10 min”** e depois **“Agora: …”**.
- [ ] Na notificação, segure e toque em **Feito**: o hábito ligado fica marcado no app.
- [ ] **Adiar 10 min** traz a notificação de novo.
- [ ] Alarme: na Agenda, edite uma atividade para daqui a 5 min e ligue **Tocar como alarme**.
      Bloqueie a tela: deve tocar como o alarme do Relógio (iOS 26).
- [ ] Alarme de acordar: Configurações → Notificações e alarmes → Alarme para acordar.

## 4. Pontos
- [ ] Marque Acordar dentro de 30 min do horário: o anel do Hoje mostra os pontos.
- [ ] Mude o horário de acordar na Agenda para 2 h atrás e tente marcar: aparece **Fora do horário**.

## 5. Treino
- [ ] Iniciar treino → marcar séries → o timer de descanso aparece; bloqueie a tela e espere
      chegar a notificação **Descanso terminou**.
- [ ] Finalizar → resumo com calorias (precisa do peso no perfil) e mapa muscular colorido.
- [ ] Fotos dos exercícios carregam na busca de exercícios.

## 6. Calendário
- [ ] Agenda → ícone de calendário → **Enviar rotina ao Calendário**. No app Calendário aparece
      o calendário **MDL** com as atividades repetindo.
- [ ] Compromissos seus do Calendário aparecem na Agenda do dia.

## 7. Grupo (depois de eu ligar o servidor)
- [ ] Grupo → nome + cor → Criar grupo → aparece o código.
- [ ] Theo entra com o código; os dois aparecem no ranking de hoje.
- [ ] Postar uma foto no Feed; aparece para o outro.

## 8. Fotos periódicas
- [ ] Configurações → Notificações e alarmes → Fotos a cada 7 dias (mínimo). Para testar já,
      me avise que eu gero uma versão de teste com o prazo vencido.
