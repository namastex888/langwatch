Feature: SMTP email provider for self-hosted LangWatch
  Self-hosted operators can deliver password-reset and invitation emails through
  a standard authenticated SMTP relay without requiring SendGrid or AWS SES.

  @unit
  Scenario: Send email through an authenticated TLS SMTP relay
    Given SENDGRID_API_KEY and AWS SES are not configured
    And SMTP_HOST, SMTP_PORT, SMTP_USER, and SMTP_PASSWORD are configured
    And SMTP_SECURE is true
    When LangWatch sends a password-reset email
    Then it creates a secure SMTP transport with those settings
    And it sends the rendered message through that transport

  @unit
  Scenario: Treat SMTP as an available email provider
    Given a complete SMTP configuration is present
    When the public environment reports email-provider availability
    Then HAS_EMAIL_PROVIDER_KEY is true

  @unit
  Scenario: Reject an incomplete SMTP configuration
    Given only part of the SMTP configuration is present
    When LangWatch attempts to send an email
    Then it reports that no email sending method is available
