# Sabuflix

O Sabuflix é um aplicativo de cinema cult feito em Flutter. Nesta versão do catálogo, o botão “Assistir” abre o trailer no YouTube. Os filmes e episódios completos ficam fora do protótipo.

[Baixar o APK mais recente para Android](https://github.com/arturseixas/sabuflix/releases/latest/download/sabuflix.apk)

## Como escolher o que ver

Se você já sabe o nome do filme ou da série, vá em **Buscar**. Se ainda está escolhendo, o Início mostra o que está em alta, os títulos mais aclamados e as novidades do ano. Em **Coleção**, você pode filtrar por gênero, separar filmes de séries e ordenar por popularidade, avaliação ou ano.

Na página de cada título, você encontra a sinopse, a direção, o elenco, a nota do IMDb e sugestões de títulos parecidos. Nas séries, os episódios ficam organizados por temporada.

O app guarda no aparelho os títulos que você salvou em **Minha Lista**. Para voltar a uma página que abriu há pouco, procure **Continuar explorando**.

## Desenvolvimento

Com o Flutter instalado e um aparelho ou emulador conectado, rode os comandos na raiz do projeto.

```bash
flutter pub get
flutter analyze && flutter test
flutter run
```

Para gerar o APK, execute `flutter build apk --release`. O arquivo fica em `build/app/outputs/flutter-apk/app-release.apk`.

O fluxo [apk.yml](.github/workflows/apk.yml) compila o APK e publica o arquivo em Releases. Alterações apenas em Markdown não disparam essa compilação.

### Estrutura do projeto

```
lib/
  core/      tema (cores e tipografia), tradução de gêneros
  data/      catálogo, modelos, Minha Lista
  screens/   Início, Coleção, Buscar, Minha Lista, Detalhes, navegação
  widgets/   componentes (botões, capas, fileiras)
test/        testes do catálogo com respostas simuladas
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
