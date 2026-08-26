import { env } from "../../env.mjs";

type EmailProviderEnvironment = Pick<
  typeof env,
  | "SENDGRID_API_KEY"
  | "USE_AWS_SES"
  | "AWS_REGION"
  | "SMTP_HOST"
  | "SMTP_PORT"
  | "SMTP_USER"
  | "SMTP_PASSWORD"
>;

export const hasSmtpConfig = (
  source: EmailProviderEnvironment = env,
): boolean =>
  !!(
    source.SMTP_HOST &&
    source.SMTP_PORT &&
    source.SMTP_USER &&
    source.SMTP_PASSWORD
  );

export const hasEmailProviderConfig = (
  source: EmailProviderEnvironment = env,
): boolean =>
  !!source.SENDGRID_API_KEY ||
  !!(source.USE_AWS_SES && source.AWS_REGION) ||
  hasSmtpConfig(source);
