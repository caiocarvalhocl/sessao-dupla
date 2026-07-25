import {onDocumentUpdated} from "firebase-functions/v2/firestore";
import {logger} from "firebase-functions/v2";
import {getFirestore} from "firebase-admin/firestore";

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

    for (const field of ["reactions", "verdicts"] as const) {
      const reactors = changedReactors(before[field], after[field]);
      if (reactors.length === 0) continue;

      for (const {uid, value} of reactors) {
        jobs.push(notify(coupleId, itemId, after, uid, value, field));
      }
    }

    if (jobs.length === 0) return;
    await Promise.allSettled(jobs);
  },
);

async function notify(
  coupleId: string,
  itemId: string,
  item: FirebaseFirestore.DocumentData,
  actorUid: string,
  value: string,
  field: "reactions" | "verdicts",
): Promise<void> {
  const db = getFirestore();
  const couple = await db.doc(`couples/${coupleId}`).get();
  if (!couple.exists) return;

  const members: string[] = couple.get("members") ?? [];
  // Nunca notifique quem executou a acao.
  const partnerId = members.find((member) => member !== actorUid);
  if (!partnerId) return;

  const names = couple.get("memberNames") ?? {};
  const actorName: string = names[actorUid] || "Seu par";
  const emoji = EMOJI[value] ?? "";
  const verb = field === "verdicts" ? "deu o veredito" : "reagiu";

  logger.info("Notificando reacao", {coupleId, itemId, actorUid, value});

  await sendToUser(
    partnerId,
    {
      title: `${actorName} ${verb} ${emoji}`.trim(),
      body: item.title ?? "Um item da lista de vocês",
    },
    {
      type: field === "verdicts" ? "item_verdict" : "item_reaction",
      coupleId,
      itemId,
    },
  );
}
