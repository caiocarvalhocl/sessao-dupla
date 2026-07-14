import {onDocumentCreated} from "firebase-functions/v2/firestore";
import {initializeApp} from "firebase-admin/app";
import {getFirestore} from "firebase-admin/firestore";
import {getMessaging} from "firebase-admin/messaging";

initializeApp();

/**
 * Dispara quando um item novo entra na watchlist de um casal e notifica
 * o OUTRO membro (quem adicionou nao precisa ser avisado de si mesmo).
 *
 * Roda no servidor de proposito: se fosse o app de quem adicionou que
 * enviasse o push, qualquer cliente adulterado poderia notificar
 * qualquer usuario.
 */
export const notifyPartnerOnAdd = onDocumentCreated(
  {
    document: "couples/{coupleId}/watchlist/{itemId}",
    region: "southamerica-east1",
  },
  async (event) => {
    const item = event.data?.data();
    if (!item) return;

    const db = getFirestore();
    const couple = await db.doc(`couples/${event.params.coupleId}`).get();
    const members: string[] = couple.get("members") ?? [];
    const partnerId = members.find((member) => member !== item.addedBy);
    if (!partnerId) return; // casal ainda sem o segundo membro

    const partner = await db.doc(`users/${partnerId}`).get();
    const token: string | undefined = partner.get("fcmToken");
    if (!token) return; // parceiro nunca abriu o app com push permitido

    await getMessaging().send({
      token,
      notification: {
        title: "Sessão Dupla",
        body: `${item.addedByName} adicionou "${item.title}" à lista de vocês`,
      },
    });
  },
);
