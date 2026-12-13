# Sessão Dupla

Watchlist compartilhada para casais. Busca o título na TMDB, salva na lista
dos dois em tempo real e mostra em quais plataformas de streaming ele está
disponível no Brasil.

## Screenshots

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/01_entrar.jpeg" width="200"><br><sub>Entrar</sub></td>
    <td align="center"><img src="docs/screenshots/02_criar_conta.jpeg" width="200"><br><sub>Criar conta</sub></td>
    <td align="center"><img src="docs/screenshots/03_lista.jpeg" width="200"><br><sub>Nossa lista</sub></td>
    <td align="center"><img src="docs/screenshots/04_buscar.jpeg" width="200"><br><sub>Buscar</sub></td>
    <td align="center"><img src="docs/screenshots/05_perfil.jpeg" width="200"><br><sub>Perfil</sub></td>
  </tr>
</table>

## Stack

- **Flutter** (Android, iOS e Web) com **Riverpod** manual (Notifier, sem codegen)
- **Firebase Spark** com Firestore (dados, fotos de perfil e sync), Auth
  (email/senha e Google) e Cloud Messaging
- **Cloudflare Workers** no plano gratuito para envio de push via FCM HTTP v1
- **TMDB** via Dio (busca, detalhes, disponibilidade de streaming)
- **go_router** com StatefulShellRoute (abas: Lista, Buscar, Perfil)
- **cached_network_image** (posters com cache em disco)

## Arquitetura

Feature-first: cada funcionalidade vive em `lib/features/<nome>` com camadas
`data`, `domain` e `presentation`. Código transversal (tema, router, cliente
Dio, providers do Firebase) fica em `lib/core`.

```
lib/
  core/           # tema, router, config TMDB, Dio, providers Firebase
  features/
    auth/         # login, cadastro, pareamento por código de convite
    watchlist/    # lista do casal, busca TMDB, detalhes + onde assistir
    profile/      # perfil, código de convite, sobre
    notifications/# cadastro de aparelhos e recebimento de push
worker/           # endpoint de envio de push
```

### Modelo de dados (Firestore)

```
users/{uid}                     # nome, email, coupleId, photoUrl, fcmToken legado
users/{uid}/devices/{deviceId}   # token FCM por aparelho
inviteCodes/{code}              # coupleId (lookup do convite sem expor couples)
couples/{coupleId}              # members[], memberNames{}, memberPhotos{}, inviteCode
couples/{coupleId}/watchlist/{mediaType_tmdbId}
                                # título, poster, ano, quem adicionou,
                                # status: to_watch | unfinished | watched
```

Fotos de perfil são gravadas como data URI JPEG de até 200 mil caracteres
em `users/{uid}.photoUrl` e `couples/{coupleId}.memberPhotos.{uid}`.

O id do item é determinístico (`movie_550`). Adicionar um filme que já está
ativo mantém o registro existente. As regras de acesso estão em
`firestore.rules` e precisam ser publicadas no Console (Firestore Database >
Rules > Publish) sempre que mudarem.

### Layout responsivo (web/desktop)

As telas depois do login (lista, busca, perfil, detalhe) ficam dentro de um
`Center` + `ConstrainedBox(maxWidth: 640)` — em `ShellScaffold` para as três
abas, e no bloco de texto de `DetailsScreen` (o backdrop continua full-bleed).
Sem isso, os cards esticam borda a borda em janela larga de desktop. Login e
pareamento já seguiam esse padrão (maxWidth 420, formulário mais estreito).

## Rodando o projeto

1. **Firebase**: com `firebase login` feito, rode `flutterfire configure` na
   raiz, selecionando o projeto e marcando **Android e iOS**. Isso gera
   `lib/firebase_options.dart`, `android/app/google-services.json` e
   `ios/Runner/GoogleService-Info.plist`. Atenção: até agora o configure foi
   rodado só com Android; antes do primeiro build iOS (Codemagic), rode de
   novo marcando as duas plataformas.
2. **Dependências**: `flutter pub get`.
3. **Token da TMDB**: gere o Read Access Token em themoviedb.org e rode com
   `flutter run --dart-define=TMDB_TOKEN=seu_token`. O token nunca entra no
   código nem no Git.
4. **Regras**: publique o conteúdo de `firestore.rules` no Console.

### Testando o fluxo do casal

Dois dispositivos (dois emuladores, ou emulador + celular físico), uma conta
em cada. Um cria o casal e gera o código de 6 letras; o outro entra com o
código. A lista sincroniza em tempo real entre os dois.

## Troubleshooting

### Erro "Type 'FirebasePlugin' not found" ao compilar

Em julho de 2026, firebase_auth 6.5.x e cloud_firestore 6.7.x foram publicados
referenciando uma classe que só existe em firebase_core_platform_interface
8.0.0, sem declarar essa dependência. O pubspec deste projeto contorna isso
com tetos de versão e um `dependency_overrides` fixando
`firebase_core_platform_interface: ^6.0.3`.

Quando o Firebase corrigir a release, remova o bloco `dependency_overrides`
e os tetos (`<6.5.0`, `<6.7.0`), rode `flutter pub upgrade` e, se compilar
limpo, a correção upstream chegou e o workaround pode sumir.

### Lembrete: pacotes FlutterFire sobem juntos

firebase_core, firebase_auth, cloud_firestore e firebase_messaging são uma
família versionada em bloco. Nunca atualize um isolado.

### "Requests from this Android client application ... are blocked" /
### `API_KEY_ANDROID_APP_BLOCKED` no login com Google ou reset de senha

A chave de API Android do Google Cloud está restrita por SHA-1 + package
name, e o certificado do build atual não está cadastrado nela. Pegue o
SHA-1 do keystore em uso (`cd android && ./gradlew signingReport`, variante
`debug` para desenvolvimento) e cadastre em dois lugares — normalmente o
primeiro já propaga pro segundo, mas confira os dois se o erro persistir:

1. Firebase Console > Project settings > app Android > SHA certificate
   fingerprints > Add fingerprint.
2. Google Cloud Console > APIs & Services > Credentials > chave "Android key
   (auto created by Firebase)" > Application restrictions > confira se o
   SHA-1 atual está na lista de package name + fingerprint.

Depois de cadastrar, espere alguns minutos e feche o app por completo antes
de tentar de novo (hot reload não basta; o Google Play Services guarda
cache negativo).

## Roadmap

1. ~~Auth + pareamento por código~~ ✔
2. ~~Watchlist em tempo real (3 estados) + busca TMDB + onde assistir~~ ✔
3. ~~Push para adições, reações e comentários~~ ✔
4. ~~Login com Google, recuperação de senha, edição de perfil~~ ✔
5. ~~Filtros por tipo e gênero, busca na lista, roleta (só com streaming
   disponível), modo offline, erros da TMDB~~ ✔
6. ~~Layout responsivo para web/desktop~~ ✔
7. Publicação: conta Apple Developer (manual), pipeline Codemagic
   (codemagic.yaml pronto) + TestFlight, Play Console

## Push notifications

O app chama `POST /notify` no Worker depois de gravar um item novo, uma reação
ou um comentário. O Worker valida o ID token do Firebase, consulta os dados
no Firestore e envia o push aos aparelhos do outro membro do casal. Para
instalações antigas, há fallback para `users/{uid}.fcmToken`.

No Firebase Console, abra **Configurações do projeto > Contas de serviço**
e gere uma chave privada JSON da conta de serviço do projeto com acesso ao
Firestore e ao FCM. Guarde o arquivo fora do repositório. Com uma conta
Cloudflare no plano gratuito, rode a partir da raiz do projeto:

```sh
cd worker
npx wrangler deploy
npx wrangler secret put SERVICE_ACCOUNT < /caminho/para/chave.json
```

Use a URL publicada com o sufixo `/notify` em
`--dart-define=PUSH_URL=https://<worker>.workers.dev/notify` no build local
ou na variável `PUSH_URL` do Codemagic. Com o valor vazio, o app grava as
alterações sem solicitar envio de push.

Os testes do Worker rodam com `node --test worker/test/*.test.mjs` a partir
da raiz.

Com o app aberto a mensagem vira SnackBar; em segundo plano o sistema
mostra a notificação sozinho. Emulador precisa da imagem "Google Play"
para receber push.

## Login com Google

Implementado via signInWithProvider do firebase_auth (sem pacote extra).
Antes de funcionar, no Firebase Console:

1. Authentication > Sign-in method > ativar o provedor Google.
2. Project settings > seu app Android > adicionar a impressão digital
   SHA-1. Para descobrir a sua: `cd android && ./gradlew signingReport`
   (use a do build debug para desenvolvimento e a da keystore de release
   antes de publicar).

## Publicação (Codemagic)

O arquivo codemagic.yaml define dois workflows: APK Android e IPA para o
TestFlight. Pré-requisitos manuais listados no cabeçalho do próprio
arquivo: conta Apple Developer Program (99 USD/ano), integração App Store
Connect no Codemagic, grupo de variáveis com `TMDB_TOKEN` e `PUSH_URL`, e o
GoogleService-Info.plist do iOS gerado via `flutterfire configure`
(ainda pendente neste repositório).

## Atribuições obrigatórias

- **TMDB**: "This product uses the TMDB API but is not endorsed or certified
  by TMDB." (exibido na tela de Perfil)
- **JustWatch**: a disponibilidade de streaming vem da parceria TMDB +
  JustWatch e exige o selo de atribuição em **toda** tela que exibir essa
  informação (componente `JustWatchAttribution`, já aplicado na tela de
  detalhes). Descumprir pode revogar o acesso à API.
