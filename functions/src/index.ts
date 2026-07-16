import {onDocumentCreated} from "firebase-functions/v2/firestore";
import {logger} from "firebase-functions/v2";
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
    const {coupleId, itemId} = event.params;
    const item = event.data?.data();
    if (!item) {
      logger.warn("Evento sem dados", {coupleId, itemId});
      return;
    }
    logger.info("Item criado", {coupleId, itemId, title: item.title, addedBy: item.addedBy});

    const db = getFirestore();
    const couple = await db.doc(`couples/${coupleId}`).get();
    if (!couple.exists) {
      logger.error("Documento do casal não existe", {coupleId});
      return;
    }

    const members: string[] = couple.get("members") ?? [];
    logger.info("Membros do casal", {coupleId, members});
    const partnerId = members.find((member) => member !== item.addedBy);
    if (!partnerId) {
      logger.info("Casal ainda sem o segundo membro, nada para notificar", {
        coupleId,
      });
      return;
    }

    const partner = await db.doc(`users/${partnerId}`).get();
    const token: string | undefined = partner.get("fcmToken");
    if (!token) {
      logger.warn("Parceiro sem fcmToken salvo, push não pode ser enviado", {
        partnerId,
      });
      return;
    }

    // Itens antigos podem ter sido salvos com addedByName vazio (corrida
    // entre o cadastro e o updateDisplayName). Busca no Firestore como
    // fallback.
    let adderName: string = item.addedByName || "";
    if (!adderName) {
      const adder = await db.doc(`users/${item.addedBy}`).get();
      adderName = adder.get("name") || "Seu par";
    }

    logger.info("Enviando push", {partnerId, tokenPrefix: token.slice(0, 12)});
    try {
      const response = await getMessaging().send({
        token,
        notification: {
          title: "Sessão Dupla",
          body: `${adderName} adicionou "${item.title}" à lista de vocês`,
        },
      });
      logger.info("Push enviado com sucesso", {partnerId, response});
    } catch (error) {
      logger.error("FCM recusou o envio", {partnerId, error: String(error)});
    }
  },
);