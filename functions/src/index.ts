import {onDocumentCreated} from "firebase-functions/v2/firestore";
import {logger} from "firebase-functions/v2";
import {initializeApp} from "firebase-admin/app";
import {
  getFirestore,
  DocumentReference,
  QueryDocumentSnapshot,
} from "firebase-admin/firestore";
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

    // Um usuario pode ter varios aparelhos (celular pessoal, celular de
    // trabalho, iPhone de teste). A subcolecao devices guarda um documento
    // por aparelho; users/{uid}.fcmToken e o modelo antigo, de token unico,
    // que sobrevivia apenas ao ultimo aparelho que abriu o app e por isso
    // fazia a notificacao parecer intermitente. O caminho antigo continua
    // como reserva enquanto houver instalacao sem atualizar.
    const devices = await db.collection(`users/${partnerId}/devices`).get();
    type Target = {token: string; ref?: DocumentReference};
    let targets: Target[] = devices.docs
      .map((doc: QueryDocumentSnapshot): Target => ({
        token: doc.get("token") as string,
        ref: doc.ref,
      }))
      .filter((target: Target) => Boolean(target.token));

    if (targets.length === 0) {
      const partner = await db.doc(`users/${partnerId}`).get();
      const legacyToken: string | undefined = partner.get("fcmToken");
      if (!legacyToken) {
        logger.warn("Parceiro sem aparelho registrado, nada a enviar", {
          partnerId,
        });
        return;
      }
      logger.info("Usando o token antigo (sem subcolecao devices)", {
        partnerId,
      });
      targets = [{token: legacyToken}];
    }

    // Itens antigos podem ter sido salvos com addedByName vazio (corrida
    // entre o cadastro e o updateDisplayName). Busca no Firestore como
    // fallback.
    let adderName: string = item.addedByName || "";
    if (!adderName) {
      const adder = await db.doc(`users/${item.addedBy}`).get();
      adderName = adder.get("name") || "Seu par";
    }

    const notification = {
      title: "Sessão Dupla",
      body: `${adderName} adicionou "${item.title}" à lista de vocês`,
    };

    logger.info("Enviando push", {partnerId, devices: targets.length});

    // allSettled e nao all: um aparelho com token morto nao pode impedir a
    // entrega nos outros.
    await Promise.allSettled(
      targets.map(async (target) => {
        const prefix = target.token.slice(0, 12);
        try {
          const result = await sendFcmMessage({
            token: target.token,
            notification,
            // Sem prioridade alta o Android segura a entrega enquanto o
            // aparelho está em doze mode, que é o estado normal de um
            // celular parado no bolso: exatamente quando a notificação
            // importa.
            android: {priority: "high"},
            // Exige a chave de autenticacao APNs cadastrada no Firebase,
            // e ela precisa cobrir Sandbox E Producao: chave restrita a
            // Sandbox faz a Apple recusar builds de TestFlight com 403
            // BadEnvironmentKeyInToken, mascarado pelo FCM como
            // THIRD_PARTY_AUTH_ERROR.
            apns: {
              headers: {"apns-priority": "10"},
              payload: {aps: {sound: "default"}},
            },
          });

          if (result.ok) {
            logger.info("Push enviado com sucesso", {partnerId, prefix});
            return;
          }

          // Aparelho que desinstalou ou reinstalou o app. Apagar evita que
          // a função continue tentando entregar num destino morto para
          // sempre.
          if (result.status === 404 && result.body.includes("UNREGISTERED")) {
            logger.warn("Token inválido, removendo o aparelho", {
              partnerId,
              prefix,
            });
            if (target.ref) {
              await target.ref.delete();
            } else {
              await db.doc(`users/${partnerId}`).update({fcmToken: null});
            }
            return;
          }

          logger.error("FCM recusou o envio", {
            partnerId,
            prefix,
            status: result.status,
            body: result.body,
          });
        } catch (error) {
          logger.error("Falha ao chamar a API do FCM", {
            partnerId,
            prefix,
            error: String(error),
          });
        }
      }),
    );
  },
);

export {notifyPartnerOnReaction} from "./reactions";