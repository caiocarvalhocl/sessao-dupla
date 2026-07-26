import {onDocumentUpdated} from "firebase-functions/v2/firestore";
import {logger} from "firebase-functions/v2";
import {getFirestore, DocumentData} from "firebase-admin/firestore";

import {sendToUser} from "./messaging";

/** Espelho do enum Dart em item_reaction.dart. Se mudar la, mude aqui. */
const EMOJI: Record<string, string> = {
  loved: "\u{1F60D}",
  liked: "\u{1F44D}",
  curious: "\u{1F440}",
  meh: "\u{1F610}",
  sleepy: "\u{1F634}",
  nope: "\u{1F645}",
};

type ReactionMap = Record<string, {value?: string}>;
type CommentMap = Record<string, {text?: string}>;

/** Campos de reacao (enum fechado) e de comentario (texto livre). */
const REACTION_FIELDS = ["reactions", "verdicts"] as const;
const COMMENT_FIELDS = ["comments", "verdictComments"] as const;

type ReactionField = (typeof REACTION_FIELDS)[number];
type CommentField = (typeof COMMENT_FIELDS)[number];

/**
 * Uids cuja reacao MUDOU DE VALOR entre before e after.
 *
 * Debounce natural: trocar o emoji tres vezes enquanto decide gera tres
 * escritas, mas so notificamos quando o valor de fato mudou. Reacao removida
 * tambem nao notifica.
 */
function changedReactors(before: ReactionMap = {}, after: ReactionMap = {}) {
  const changed: Array<{uid: string; value: string}> = [];
  for (const uid of Object.keys(after)) {
    const previous = before[uid]?.value;
    const current = after[uid]?.value;
    if (current && current !== previous) changed.push({uid, value: current});
  }
  return changed;
}

/**
 * Uids cujo comentario MUDOU DE TEXTO entre before e after.
 *
 * Mesma logica do changedReactors, comparando texto em vez de enum. Editar o
 * comentario notifica de novo de proposito: o conteudo mudou, e e o conteudo
 * que interessa ao parceiro. Apagar nao notifica.
 */
function changedCommenters(before: CommentMap = {}, after: CommentMap = {}) {
  const changed: Array<{uid: string; text: string}> = [];
  for (const uid of Object.keys(after)) {
    const previous = before[uid]?.text;
    const current = after[uid]?.text;
    if (current && current !== previous) changed.push({uid, text: current});
  }
  return changed;
}

/**
 * Notifica o parceiro quando alguem reage a um item da lista.
 *
 * Roda no servidor pelo mesmo motivo do notifyPartnerOnAdd: se o push saisse do
 * aparelho de quem reagiu, um cliente adulterado poderia notificar qualquer um.
 */
export const notifyPartnerOnReaction = onDocumentUpdated(
  {
    document: "couples/{coupleId}/watchlist/{itemId}",
    region: "southamerica-east1",
  },
  async (event) => {
    const {coupleId, itemId} = event.params;
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!before || !after) return;

    const jobs: Array<Promise<void>> = [];

    for (const field of REACTION_FIELDS) {
      const reactors = changedReactors(before[field], after[field]);
      for (const {uid, value} of reactors) {
        jobs.push(notifyReaction(coupleId, itemId, after, uid, value, field));
      }
    }

    for (const field of COMMENT_FIELDS) {
      const commenters = changedCommenters(before[field], after[field]);
      for (const {uid, text} of commenters) {
        jobs.push(notifyComment(coupleId, itemId, after, uid, text, field));
      }
    }

    if (jobs.length === 0) return;
    await Promise.allSettled(jobs);
  },
);

/**
 * Resolve parceiro e nome do autor, comum as duas notificacoes.
 *
 * Devolve null quando nao ha para quem notificar, o que acontece antes do
 * casal estar formado.
 */
async function resolveTarget(coupleId: string, actorUid: string) {
  const db = getFirestore();
  const couple = await db.doc(`couples/${coupleId}`).get();
  if (!couple.exists) return null;

  const members: string[] = couple.get("members") ?? [];
  // Nunca notifique quem executou a acao.
  const partnerId = members.find((member) => member !== actorUid);
  if (!partnerId) return null;

  const names = couple.get("memberNames") ?? {};
  const actorName: string = names[actorUid] || "Seu par";
  return {partnerId, actorName};
}

async function notifyReaction(
  coupleId: string,
  itemId: string,
  item: DocumentData,
  actorUid: string,
  value: string,
  field: ReactionField,
): Promise<void> {
  const target = await resolveTarget(coupleId, actorUid);
  if (!target) return;

  const emoji = EMOJI[value] ?? "";
  const verb = field === "verdicts" ? "deu o veredito" : "reagiu";

  logger.info("Notificando reacao", {coupleId, itemId, actorUid, value});

  await sendToUser(
    target.partnerId,
    {
      title: `${target.actorName} ${verb} ${emoji}`.trim(),
      body: item.title ?? "Um item da lista de vocês",
    },
    {
      type: field === "verdicts" ? "item_verdict" : "item_reaction",
      coupleId,
      itemId,
    },
  );
}

async function notifyComment(
  coupleId: string,
  itemId: string,
  item: DocumentData,
  actorUid: string,
  text: string,
  field: CommentField,
): Promise<void> {
  const target = await resolveTarget(coupleId, actorUid);
  if (!target) return;

  const verb = field === "verdictComments" ? "comentou depois de ver" :
    "comentou";
  const title = item.title ?? "um item da lista";

  // O texto do comentario vai no corpo, e nao no titulo, porque o titulo e
  // truncado cedo nas duas plataformas. O comentario E a informacao aqui:
  // "Ana comentou" sem o texto obriga a abrir o app para descobrir o que ela
  // disse, que e exatamente o atrito que a notificacao deveria evitar.
  //
  // O corte em 120 usa slice, que conta unidades UTF-16 e poderia partir um
  // emoji ao meio. Aqui isso e aceitavel e la no app nao era: o limite do
  // editor e 140 code points, entao o corte quase nunca acontece, e quando
  // acontecer produz um caractere de substituicao no fim de uma previa, nao
  // um dado corrompido no banco.
  const preview = text.length > 120 ? `${text.slice(0, 120)}…` : text;

  logger.info("Notificando comentario", {coupleId, itemId, actorUid, field});

  await sendToUser(
    target.partnerId,
    {
      title: `${target.actorName} ${verb}: ${title}`,
      body: preview,
    },
    {
      type: field === "verdictComments" ? "item_verdict_comment" :
        "item_comment",
      coupleId,
      itemId,
    },
  );
}
