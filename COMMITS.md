# Plano de commits

Quatro commits, nesta ordem. Rode `flutter analyze` entre cada um, nao no
final: erro achado no commit 1 e barato, achado depois de tudo voce nao sabe
qual mudanca quebrou.

---

## Commit 0 - Corrigir o `add()` que reescreve o documento

Este e independente das tres features e conserta um bug que ja existe hoje.

`WatchlistRepository.add()` faz `set(item.toMap())` com id deterministico.
Nao duplica, mas reescreve o documento inteiro: re-adicionar pela busca um
filme ja marcado como assistido volta o status para "quero ver". Com reacoes e
progresso no mesmo documento, passaria a apagar os dois tambem.

Arquivos: `lib/features/watchlist/data/watchlist_repository.dart`

`add()` agora retorna `bool` (false = ja estava na lista). Ajuste a chamada na
`search_screen.dart` para avisar em vez de fingir que adicionou.

```bash
git commit -m "fix(watchlist): re-adicionar item nao reescreve o documento

add() usava set() com id deterministico, o que nao duplicava mas
reescrevia o doc inteiro: um titulo ja marcado como assistido
voltava para 'quero ver' ao ser adicionado de novo pela busca.

Passa a checar existencia e virar no-op, devolvendo bool para a
tela poder avisar que o item ja esta na lista."
```

---

## Commit 1 - Foto de perfil

```
lib/core/providers/member_providers.dart                        [novo]
lib/features/profile/data/avatar_repository.dart                [novo]
lib/features/profile/presentation/widgets/member_avatar.dart    [novo]
lib/features/profile/presentation/widgets/avatar_picker.dart    [novo]
lib/features/profile/presentation/profile_screen.dart           [editar]
storage.rules                                                   [novo]
firebase.json                                                   [editar]
pubspec.yaml                                                    [editar]
main.dart (ou onde memberNameSyncProvider e observado)          [editar]
```

```bash
flutter pub add firebase_storage image_picker
```

Na `ProfileScreen`, insira `const AvatarPicker()` acima do nome. Onde voce ja
observa `memberNameSyncProvider`, observe tambem `memberPhotoSyncProvider`.

Em `firebase.json`, adicione `"storage": { "rules": "storage.rules" }`.

**Info.plist**: `NSCameraUsageDescription` e `NSPhotoLibraryUsageDescription`.
Sem isso o iOS nao falha, ele derruba o app, e a review do TestFlight reprova.

**Bucket**: crie em US-CENTRAL1. O tier "Always Free" do Cloud Storage so
existe em US-CENTRAL1, US-EAST1 e US-WEST1. Criar em southamerica-east1 por
simetria com as Functions so custa dinheiro; para avatar de 512px servido por
CDN a regiao nao muda latencia perceptivel.

```bash
git commit -m "feat(profile): adiciona foto de perfil personalizada

Upload via image_picker com reducao para 512px, guardado em
avatars/{uid}/{timestamp}.jpg no Cloud Storage. Nome unico por
upload resolve cache busting sem query param, e o arquivo anterior
e apagado a partir do photoPath.

users/{uid} continua canonico e privado; couples/{id}.memberPhotos
e a copia que o parceiro consegue ler, seguindo o mesmo desenho de
memberNames, ja que as regras nao deixam ninguem ler o documento de
usuario do outro.

Adiciona memberPhotoSyncProvider, gemeo do memberNameSyncProvider,
para auto-curar a propria entrada."
```

```bash
firebase deploy --only storage
```

---

## Commit 2 - Reacoes compartilhadas

```
lib/features/watchlist/domain/item_reaction.dart                        [novo]
lib/features/watchlist/domain/watch_item.dart                           [editar]
lib/features/watchlist/data/watchlist_repository.dart                   [editar]
lib/features/watchlist/presentation/widgets/reaction_bar.dart           [novo]
lib/features/watchlist/presentation/widgets/reaction_picker_sheet.dart  [novo]
lib/features/watchlist/presentation/watchlist_screen.dart               [editar]
functions/src/messaging.ts                                              [novo]
functions/src/reactions.ts                                              [novo]
functions/src/index.ts                                                  [editar]
firestore.rules                                                         [editar]
```

Em `_WatchItemCard`, adicione `ReactionBar(item: item)` abaixo do titulo.

Em `functions/src/index.ts`, acrescente no fim:

```ts
export {notifyPartnerOnReaction} from "./reactions";
```

Opcional no mesmo commit: apagar `sendFcmMessage` e o bloco de fan-out de
`index.ts` e importar de `./messaging`, deixando `notifyPartnerOnAdd` mais
curto. `messaging.ts` e extracao literal, sem mudanca de comportamento.

```bash
git commit -m "feat(watchlist): adiciona reacoes compartilhadas aos itens

Cada membro reage com um valor de enum fechado
(loved/liked/curious/meh/sleepy/nope). O emoji e so visual; o
Firestore guarda o dbValue, que e agregavel, seguindo a mesma
convencao de WatchStatus.

Reacoes vivem no mapa reactions do proprio item com o uid como
chave, evitando N+1 leituras na listagem. Escrita por caminho com
ponto (reactions.{uid}) para nao apagar a reacao do parceiro, e as
regras restringem cada um a alterar apenas a propria chave via
diff().affectedKeys().hasOnly().

Separa reactions (vontade, antes) de verdicts (veredito, depois de
assistido), porque conflatar os dois destroi o historico de gosto
de cada um.

Extrai o envio de push para messaging.ts e adiciona
notifyPartnerOnReaction, que ignora o autor da acao e so dispara
quando o valor de fato muda."
```

```bash
cd functions && npm run build && cd ..
firebase deploy --only firestore:rules,functions
```

---

## Commit 3 - Marcador de progresso compartilhado

```
lib/features/watchlist/domain/watch_progress.dart                        [novo]
lib/features/watchlist/domain/watch_item.dart                            [editar]
lib/features/watchlist/data/watchlist_repository.dart                    [editar]
lib/features/watchlist/presentation/widgets/progress_tile.dart           [novo]
lib/features/watchlist/presentation/widgets/progress_editor_sheet.dart   [novo]
lib/features/watchlist/presentation/watchlist_screen.dart                [editar]
```

`WatchProgress` NAO declara status proprio. `WatchStatus` continua sendo a
unica fonte de verdade do ciclo de vida; gravar progresso so promove `toWatch`
para `unfinished`. Marcar como assistido segue pelo menu que voce ja tem.

```bash
git commit -m "feat(watchlist): adiciona marcador de progresso compartilhado

Marcador unico por item, com temporada, episodio e minuto para
serie e apenas minuto para filme. Resolve assistir em contas de
streaming diferentes, onde a plataforma nao sincroniza o continuar
assistindo entre as duas contas.

WatchStatus continua sendo a unica fonte de verdade do ciclo de
vida: gravar progresso apenas promove toWatch para unfinished, sem
criar um segundo campo de conclusao que divergiria.

updatedBy e updatedAt dao rastreabilidade sem tornar o progresso
individual: a tela mostra quem moveu o marcador e quando.

O caminho dominante (+1 ep) custa um toque, com virada de
temporada quando a contagem da TMDB esta disponivel. Retrocesso
pede confirmacao, porque com escrita compartilhada e
ultima-escrita-vence alguem vai puxar para tras sem querer."
```

```bash
firebase deploy --only firestore:rules
```

---

## Verificacao antes de fechar

Com OS DOIS aparelhos. Metade destes casos e invisivel em teste solo.

- [ ] Os dois reagem ao mesmo item e as duas reacoes coexistem.
- [ ] Re-adicionar pela busca um item ja assistido nao volta o status.
- [ ] Avatar do parceiro aparece no card de reacao (valida memberPhotos).
- [ ] Trocar a foto reflete no outro aparelho sem restart.
- [ ] `+1 ep` no ultimo episodio da temporada vira para T+1 E1.
- [ ] Mover o marcador para tras abre o dialogo de confirmacao.
- [ ] Gravar progresso num item "quero ver" muda para "comecamos".
- [ ] Marcar como assistido troca o ReactionBar para modo veredito.
- [ ] Push de reacao chega no parceiro e NAO chega em quem reagiu.
- [ ] Trocar de emoji tres vezes seguidas gera tres pushes? Se sim, o
      debounce por valor nao esta pegando.
