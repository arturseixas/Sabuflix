# Sabuflix

O Sabuflix é um aplicativo de cinema cult feito em Flutter. Você pode assistir a filmes e séries, guardar títulos em Minha Lista e retomar um episódio de onde parou.

[Baixar o APK mais recente para Android](https://github.com/arturseixas/sabuflix/releases/latest/download/sabuflix.apk)

## Como escolher o que ver

Se você já sabe o nome do filme ou da série, vá em **Buscar**. Se ainda está escolhendo, o Início mostra o que está em alta, os títulos mais aclamados e as novidades do ano. Em **Coleção**, você pode filtrar por gênero, separar filmes de séries e ordenar por popularidade, avaliação ou ano.

Na página de cada título, você encontra a sinopse, a direção, o elenco, a nota do IMDb e sugestões de títulos parecidos. Nas séries, os episódios ficam organizados por temporada.

O app guarda no aparelho os títulos que você salvou em **Minha Lista**. Para voltar a uma página que abriu há pouco, procure **Continuar explorando**.

## Reprodução

Toque em **Assistir** ou escolha um episódio na lista da temporada. O player abre em tela cheia. Para voltar mais tarde, use **Continuar assistindo** no Início. Os trailers abrem no YouTube.

Em **Legendado**, você ouve o áudio original com legendas em português do Brasil. Se preferir **Dublado**, o app guarda a escolha. Quando não há dublagem em português, ele avisa e abre a versão legendada. Em **Versões**, deixe “Automático” ou escolha pela qualidade, pelo tamanho do arquivo e pelo áudio.

### Janela flutuante e controle pelo celular no Windows

No player, clique no ícone de janela flutuante para manter o vídeo sobre os outros aplicativos. Para voltar ao tamanho anterior, clique no ícone de expandir.

1. Conecte o computador e o celular à mesma rede de confiança.
2. Clique no ícone de celular no player e leia o QR Code com a câmera do telefone.
3. Abra o link no navegador do celular. Você pode pausar, retomar, ajustar o volume e avançar ou voltar 10 segundos.

Fechar o aviso mantém o controle ativo. Quem tiver o código e acesso à rede poderá controlar o vídeo até você escolher **Desconectar** ou sair do player.

### Como baixar no Windows

Clique em **Baixar** na página de um filme ou no ícone de download ao lado de um episódio. Escolha a versão pelo tamanho e pela qualidade. O Sabuflix baixa até dois vídeos por vez e deixa os demais na fila.

Na aba **Downloads**, você pode pausar, retomar ou cancelar uma transferência. Quando o vídeo estiver pronto, clique nele para assistir sem internet. O botão **Abrir pasta** mostra os vídeos e as legendas disponíveis em `Documentos\downloads`.

Para continuar baixando em segundo plano, minimize o Sabuflix. Se clicar em fechar durante uma transferência, escolha **Sim** para minimizar. Encerrar o aplicativo interrompe os downloads.

### Como assistir sem internet no Android

As opções de download aparecem do menor arquivo para o maior. O app confere os tamanhos no servidor e descarta links inativos, páginas da web e vídeos em HLS. O download continua em segundo plano mesmo se você fechar o app. Acompanhe o progresso pela notificação e abra **Downloads** para assistir com a legenda em português quando disponível.

### Como transmitir para a TV

Conecte a TV e o celular à mesma rede. Toque no ícone de transmissão na página do título ou no player e escolha a TV. A barra **Na TV** aparece acima da navegação e funciona como controle remoto. Mantenha o app aberto quando o vídeo passar pelo celular, inclusive nas transmissões por DLNA.

| TV | Protocolo | Legenda | Começa de onde parou | Controle de posição |
|---|---|---|---|---|
| Roku | ECP ("Play on Roku", porta 8060) — só MP4 e HLS | não | não | voltar 10 s |
| Google TV / Chromecast | Google Cast (CASTV2, porta 8009) | sim (WebVTT) | sim | sim |
| Samsung, LG e outras | DLNA / UPnP AVTransport | sim (SRT) | sim | sim |

No Roku, abra Configurações > Sistema > Configurações avançadas do sistema > Controle por aplicativos móveis > Acesso à rede e escolha **Padrão**.

## Como o Sabuflix escolhe as sugestões

Toda segunda-feira, **Sua seleção da semana** reúne até sete sugestões com base no que você assistiu e salvou. Títulos que já estão no histórico ou em Minha Lista ficam de fora.

As escolhas “Gostei” e “Não é pra mim” ajudam a ajustar as próximas sugestões. O Início também mostra “Para você”, “Porque você viu X” e “Quem viu X também viu”. O mesmo algoritmo escolhe os títulos da seção “Semelhantes”.

Você pode usar o app sem conta. Ao entrar com e-mail e senha, o Sabuflix junta os dados do aparelho aos da conta e sincroniza a lista, o histórico, as avaliações e a preferência de áudio. Sair limpa os dados locais da conta. **Excluir conta** também apaga os dados na nuvem.

## Atualizações no Android

Ao abrir o app ou voltar a ele, o Sabuflix consulta a versão mais recente no GitHub. Se houver uma atualização, você verá a mensagem do commit. Toque em **Atualizar** para baixar o APK e abrir o instalador do Android. **Depois** adia o aviso daquela versão por 12 horas. Para conferir a versão ou procurar atualizações manualmente, vá ao fim da aba Downloads.

## Desenvolvimento

Com o Flutter instalado e um aparelho ou emulador conectado, rode os comandos na raiz do projeto.

```bash
flutter pub get
flutter analyze && flutter test
flutter run
```

Para gerar o APK, execute `flutter build apk --release`. O arquivo fica em `build/app/outputs/flutter-apk/app-release.apk`.

No Windows, `flutter build windows --release` compila o aplicativo. Para gerar o instalador com o Inno Setup 6, siga as etapas de [windows.yml](.github/workflows/windows.yml). O fluxo inclui as bibliotecas do Visual C++ e testa a instalação silenciosa.

A branch `build/windows-16` fica fora das publicações automáticas do Android. O fluxo [apk.yml](.github/workflows/apk.yml) define `BUILD_NUMBER` para a verificação de atualizações. Builds locais sem esse valor não procuram novas versões.

O player usa libmpv por meio de `media_kit`.

### Estrutura do projeto

```
lib/
  cast/      transmitir: descoberta (SSDP/mDNS), Roku, Google Cast, DLNA, ponte, sessão
  core/      tema (cores e tipografia), tradução de gêneros
  data/      catálogo, legendas, reprodução, Minha Lista,
             recomendação, conta e sincronização (Supabase)
  screens/   Início, Coleção, Buscar, Minha Lista, Detalhes, Player, navegação
  widgets/   componentes (botões, capas, fileiras, Legendado/Dublado, versões)
test/        testes com respostas simuladas
```

### Recomendações

Em [recommend.dart](lib/data/recommend.dart), cada ação tem um peso. Terminar um título vale 3 pontos, assistir a pelo menos 20% vale 2 e começar vale 0,6. Abandonar logo no início pode descontar 0,5. “Gostei” soma 3,5 e “Não é pra mim” desconta 4. Salvar na lista soma 1,5, baixar soma 2 e abrir a página soma 0,3.

Assistir a mais episódios aumenta o peso da série. O peso das ações cai pela metade a cada 90 dias, até o mínimo de 35%. O cálculo considera gênero, década, tipo, elenco e país, com peso maior para a direção.

O algoritmo busca títulos dos gêneros preferidos e outros parecidos com o último que a pessoa curtiu. Para quem entrou na conta, também usa filtragem colaborativa. A classificação combina a semelhança de cosseno com o perfil, a nota do IMDb e os dados colaborativos. O filtro exclui títulos vistos, em andamento, rejeitados ou salvos. A etapa de diversidade (MMR) reduz a repetição de gêneros na mesma fileira.

### Supabase

As migrações em `supabase/migrations/` criam as tabelas `profiles`, `my_list`, `watch_progress` e `ratings`. As políticas de acesso por linha (RLS) restringem cada pessoa aos próprios dados.

- `also_watched(meta_id)` considera a popularidade dos títulos e exige pelo menos duas pessoas em comum.
- `recommend_for_me()` compara títulos por filtragem colaborativa para quem entrou na conta.
- `delete_my_account()` permite excluir a própria conta.

Para testar em um banco PostgreSQL local sem o Supabase, rode o comando abaixo na raiz do projeto.

```bash
psql -f supabase/tests/supabase_shim.sql -f supabase/migrations/*.sql -f supabase/tests/check.sql
```

### Assinatura do APK

O protótipo usa a chave de desenvolvimento `android/app/sabuflix-dev.jks` (senha `sabuflix-dev`). Com a mesma assinatura, você pode instalar uma atualização sobre a versão anterior.

Antes de distribuir o app publicamente, gere uma chave de produção. Salve a configuração abaixo em `android/key.properties` e mantenha esse arquivo fora do Git.

```properties
storeFile=/caminho/para/sabuflix-release.jks
storePassword=...
keyAlias=...
keyPassword=...
```
