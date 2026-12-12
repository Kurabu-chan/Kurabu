import { singleton } from "tsyringe";

import sgMail from "@sendgrid/mail";
import { winstonLogger } from "@kurabu/logging";
import MailServiceNoSendGridKeyError from "#errors/ServiceProviders/MailServiceNoSendGridKeyError";

@singleton()
export class MailServiceProvider {
    constructor() {
        if (!process.env.SENDGRID_API_KEY)
            throw new MailServiceNoSendGridKeyError("No sendgrid key on init");
        sgMail.setApiKey(process.env.SENDGRID_API_KEY);
    }

    public async sendText(
        recipient: string,
        subject: string,
        text: string,
        sender: string
    ): Promise<void> {
        if (this.skipSend()) {
            return;
        }
        await sgMail.send({
            from: sender,
            subject,
            text,
            to: recipient,
        });
    }

    public async sendHtml(
        recipient: string,
        subject: string,
        html: string,
        sender: string
    ): Promise<void> {
        if (this.skipSend()) {
            return;
        }
        await sgMail.send({
            from: sender,
            html,
            subject,
            to: recipient,
        });
    }

    /**
     * Local verification has no SendGrid account. A non-SG key still has to be
     * set so this provider can construct, but sending would throw and the
     * register request would never return the JWT the app needs to show the
     * code screen. The code is already stored on the user row.
     */
    private skipSend(): boolean {
        const key = process.env.SENDGRID_API_KEY ?? "";
        if (process.env.LOCALMODE && !key.startsWith("SG.")) {
            winstonLogger.warn(
                "LOCALMODE: skipped SendGrid send. Verification code remains on the user row."
            );
            return true;
        }
        return false;
    }
}
