import { beforeEach, describe, expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({
  createTransport: vi.fn(),
  sendMail: vi.fn(),
  env: {
    BASE_HOST: "https://langwatch.example.test",
    EMAIL_DEFAULT_FROM: "LangWatch <mailer@example.test>",
    SENDGRID_API_KEY: undefined as string | undefined,
    USE_AWS_SES: undefined as string | undefined,
    AWS_REGION: undefined as string | undefined,
    SMTP_HOST: "smtp.example.test" as string | undefined,
    SMTP_PORT: 465 as number | undefined,
    SMTP_SECURE: true as boolean | undefined,
    SMTP_USER: "smtp-user" as string | undefined,
    SMTP_PASSWORD: "smtp-password" as string | undefined,
  },
}));

vi.mock("nodemailer", () => ({
  default: { createTransport: mocks.createTransport },
}));

vi.mock("../../../env.mjs", () => ({ env: mocks.env }));

import { hasEmailProviderConfig } from "../emailProviderConfig";
import { sendEmail } from "../emailSender";

describe("sendEmail SMTP provider", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.createTransport.mockReturnValue({ sendMail: mocks.sendMail });
    mocks.sendMail.mockResolvedValue({ messageId: "smtp-test" });
    Object.assign(mocks.env, {
      SMTP_HOST: "smtp.example.test",
      SMTP_PORT: 465,
      SMTP_SECURE: true,
      SMTP_USER: "smtp-user",
      SMTP_PASSWORD: "smtp-password",
    });
  });

  /** @scenario Send email through an authenticated TLS SMTP relay */
  it("sends through the configured authenticated SMTP transport", async () => {
    await sendEmail({
      to: "user@example.test",
      subject: "Reset your password",
      html: "<p>Reset link</p>",
    });

    expect(mocks.createTransport).toHaveBeenCalledWith({
      host: "smtp.example.test",
      port: 465,
      secure: true,
      auth: { user: "smtp-user", pass: "smtp-password" },
    });
    expect(mocks.sendMail).toHaveBeenCalledWith({
      to: "user@example.test",
      from: "LangWatch <mailer@example.test>",
      subject: "Reset your password",
      html: "<p>Reset link</p>",
      attachments: undefined,
    });
  });

  /** @scenario Treat SMTP as an available email provider */
  it("reports a complete SMTP configuration as an available provider", () => {
    expect(hasEmailProviderConfig(mocks.env)).toBe(true);
  });

  /** @scenario Reject an incomplete SMTP configuration */
  it("rejects an incomplete SMTP configuration", async () => {
    mocks.env.SMTP_PASSWORD = undefined;

    await expect(
      sendEmail({
        to: "user@example.test",
        subject: "Reset your password",
        html: "<p>Reset link</p>",
      }),
    ).rejects.toThrow("No email sending method available");
    expect(mocks.createTransport).not.toHaveBeenCalled();
  });
});
