import {onDocumentCreated} from "firebase-functions/v2/firestore";
import {logger} from "firebase-functions/v2";
import {initializeApp} from "firebase-admin/app";
import {getFirestore} from "firebase-admin/firestore";
import {GoogleAuth} from "google-auth-library";

initializeApp();

/**
 * Envio de push via chamada direta ao endpoint REST v1 do FCM.
 *
 * Isso substitui `getMessaging().send()` do firebase-admin. Diagnostico
 * rodado nesta mesma funcao provou que a mesma service account
 * (compute@developer.gserviceaccount.com), no mesmo runtime, autentica sem
 * problema quando o token e obtido via google-auth-library, mas falhava
 * com 401 "missing required authentication credential" quando era o
 * resolvedor de credencial interno do firebase-admin fazendo a chamada de
 * mensageria. O Firestore nunca serviu de prova de que essa camada estava
 * saudavel: ele fala com o Google por um client (@google-cloud/firestore)
 * que resolve a propria credencial via google-auth-library, o mesmo
 * caminho usado aqui, e nao pelo mesmo resolvedor que o modulo de
 * mensageria do firebase-admin usa por dentro.
 *
 * O GoogleAuth fica no escopo do modulo (fora do handler) de proposito:
 * em invocacoes subsequentes na mesma instancia (warm start), o token
 * ja resolvido e reaproveitado, sem custo extra de autenticacao.
 */
const messagingAuth = new GoogleAuth({
  scopes: ["https://www.googleapis.com/auth/firebase.messaging"],
});

interface FcmResult {
  ok: boolean;
  status: number;
  body: string;
}

async function sendFcmMessage(
  message: Record<string, unknown>,
): Promise<FcmResult> {
  const projectId = await messagingAuth.getProjectId();
  const client = await messagingAuth.getClient();
  const {token} = await client.getAccessToken();

  const response = await fetch(
    `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
    {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({message}),
    },
  );

  return {ok: response.ok, status: response.status, body: await response.text()};
}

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
      const result = await sendFcmMessage({
        token,
        notification: {
          title: "Sessão Dupla",
          body: `${adderName} adicionou "${item.title}" à lista de vocês`,
        },
        // Sem prioridade alta o Android segura a entrega enquanto o
        // aparelho está em doze mode, que é o estado normal de um celular
        // parado no bolso: exatamente quando a notificação importa.
        android: {
          priority: "high",
        },
        // O bloco "apns" fica de fora ate a chave de autenticacao APNs
        // ser cadastrada no Firebase (Configuracoes do projeto > Cloud
        // Messaging > app Apple). Sem essa chave, o FCM v1 recusa QUALQUER
        // envio que inclua "apns" com THIRD_PARTY_AUTH_ERROR, mesmo para
        // destinos Android, porque nao tem credencial contra a qual
        // validar o bloco. Confirmado em producao: os dois sentidos
        // (Android -> Android e Android -> iOS) falhavam identicamente
        // enquanto esse bloco estava presente.
        //
        // Reative assim que a chave for cadastrada:
        // apns: {
        //   headers: {"apns-priority": "10"},
        //   payload: {aps: {sound: "default"}},
        // },
      });

      if (result.ok) {
        logger.info("Push enviado com sucesso", {partnerId, status: result.status});
        return;
      }

      // Token de aparelho desinstalado/reinstalado. A API v1 devolve 404
      // com errorCode UNREGISTERED no corpo. Limpar evita que a função
      // continue tentando entregar num destino morto para sempre.
      if (result.status === 404 && result.body.includes("UNREGISTERED")) {
        logger.warn("Token inválido, removendo de users/{uid}", {partnerId});
        await db.doc(`users/${partnerId}`).update({fcmToken: null});
        return;
      }

      logger.error("FCM recusou o envio", {
        partnerId,
        status: result.status,
        body: result.body,
      });
    } catch (error) {
      logger.error("Falha ao chamar a API do FCM", {
        partnerId,
        error: String(error),
      });
    }
  },
);