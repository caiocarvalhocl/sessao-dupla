import {logger} from "firebase-functions/v2";
import {getFirestore, DocumentReference, QueryDocumentSnapshot}
  from "firebase-admin/firestore";
import {GoogleAuth} from "google-auth-library";

/**
 * Extraido de index.ts sem mudanca de comportamento, para a funcao nova de
 * reacoes reaproveitar em vez de duplicar o fan-out.
 *
 * O GoogleAuth fica no escopo do modulo de proposito: em warm start o token ja
 * resolvido e reaproveitado.
 */
const messagingAuth = new GoogleAuth({
  scopes: ["https://www.googleapis.com/auth/firebase.messaging"],
});

interface FcmResult {
  ok: boolean;
  status: number;
  body: string;
}

export async function sendFcmMessage(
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

export interface PushNotification {
  title: string;
  body: string;
}

/**
 * Envia para TODOS os aparelhos de um usuario, com fallback para o token unico
 * antigo e limpeza de token morto. Mesma logica que ja roda em
 * notifyPartnerOnAdd.
 */
export async function sendToUser(
  uid: string,
  notification: PushNotification,
  data?: Record<string, string>,
): Promise<void> {
  const db = getFirestore();

  type Target = {token: string; ref?: DocumentReference};
  const devices = await db.collection(`users/${uid}/devices`).get();
  let targets: Target[] = devices.docs
    .map((doc: QueryDocumentSnapshot): Target => ({
      token: doc.get("token") as string,
      ref: doc.ref,
    }))
    .filter((target: Target) => Boolean(target.token));

  if (targets.length === 0) {
    const user = await db.doc(`users/${uid}`).get();
    const legacyToken: string | undefined = user.get("fcmToken");
    if (!legacyToken) {
      logger.warn("Usuario sem aparelho registrado, nada a enviar", {uid});
      return;
    }
    targets = [{token: legacyToken}];
  }

  // allSettled e nao all: um aparelho com token morto nao pode impedir a
  // entrega nos outros.
  await Promise.allSettled(
    targets.map(async (target) => {
      const prefix = target.token.slice(0, 12);
      try {
        const result = await sendFcmMessage({
          token: target.token,
          notification,
          ...(data ? {data} : {}),
          android: {priority: "high"},
          apns: {
            headers: {"apns-priority": "10"},
            payload: {aps: {sound: "default"}},
          },
        });

        if (result.ok) return;

        if (result.status === 404 && result.body.includes("UNREGISTERED")) {
          logger.warn("Token invalido, removendo o aparelho", {uid, prefix});
          if (target.ref) {
            await target.ref.delete();
          } else {
            await db.doc(`users/${uid}`).update({fcmToken: null});
          }
          return;
        }

        logger.error("FCM recusou o envio", {
          uid, prefix, status: result.status, body: result.body,
        });
      } catch (error) {
        logger.error("Falha ao chamar a API do FCM", {
          uid, prefix, error: String(error),
        });
      }
    }),
  );
}
