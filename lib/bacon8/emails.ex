defmodule Bacon8.Emails do
  import Swoosh.Email

  defp from_email, do: System.get_env("FROM_EMAIL") || "no-reply@bacon8.net"
  defp from_name, do: System.get_env("FROM_NAME") || "Bacon8"

  # A name is whatever the person signing up typed, and the letter goes to the address they typed: no markup of theirs in it.
  defp h(text), do: text |> to_string() |> Plug.HTML.html_escape()

  # Where replies go when the sender is a no-reply address (e.g. support@).
  # Unset or empty: no Reply-To header.
  defp put_reply_to(email) do
    case System.get_env("REPLY_TO_EMAIL") do
      address when is_binary(address) and address != "" -> reply_to(email, address)
      _ -> email
    end
  end

  def password_reset_email(user, reset_url) do
    new()
    |> to(user.email)
    |> from({from_name(), from_email()})
    |> put_reply_to()
    |> subject("Reset your Bacon8 password")
    |> html_body(password_reset_html_body(user, reset_url))
    |> text_body(password_reset_text_body(user, reset_url))
  end

  def verification_email(user, verification_code) do
    new()
    |> to(user.email)
    |> from({from_name(), from_email()})
    |> put_reply_to()
    |> subject("Verify your Bacon8 account")
    |> html_body(verification_html_body(user, verification_code))
    |> text_body(verification_text_body(user, verification_code))
  end

  @doc """
  The code that makes `address` an account's (Bacon8.Accounts.EmailChange). It may reach a stranger, so nothing that a person
  typed is in it, the account's name included.
  """
  def new_address_email(address, code) do
    new()
    |> to(address)
    |> from({from_name(), from_email()})
    |> put_reply_to()
    |> subject("Confirm your new Bacon8 address")
    |> html_body(new_address_html_body(code))
    |> text_body(new_address_text_body(code))
  end

  @doc """
  Tells the address an account had (`old`) that it is another now (Bacon8.Accounts.EmailChange). Of the new one it shows as much as
  its owner knows it by: this letter may be read by whoever has the old mailbox today.
  """
  def address_changed_email(old, new) do
    new()
    |> to(old)
    |> from({from_name(), from_email()})
    |> put_reply_to()
    |> subject("Your Bacon8 address was changed")
    |> text_body("""
    Hi there,

    The address of your Bacon8 account was changed from this one to #{veiled(new)}. Signing in and our mail use the new one from now on.

    If that was you, there is nothing to do.

    If it wasn't, somebody has your password: answer this letter at once, or write to support@bacon8.net from this address, and we will help you get your account back.

    Thanks,
    The Bacon8 Team
    """)
  end

  # a***@example.com
  defp veiled(address) do
    [name, domain] = String.split(address, "@", parts: 2)
    String.first(name) <> "***@" <> domain
  end

  defp password_reset_html_body(user, reset_url) do
    """
    <!DOCTYPE html>
    <html>
    <head>
        <meta charset="utf-8">
        <title>Reset Your Password</title>
        <style>
            body { font-family: Arial, sans-serif; line-height: 1.6; color: #333; }
            .container { max-width: 600px; margin: 0 auto; padding: 20px; }
            .header { background: #3B82F6; color: white; padding: 20px; text-align: center; }
            .content { padding: 30px 20px; background: #f9f9f9; }
            .button { display: inline-block; background: #3B82F6; color: white; padding: 12px 24px; 
                     text-decoration: none; border-radius: 4px; margin: 20px 0; }
            .footer { padding: 20px; text-align: center; color: #666; font-size: 14px; }
            .rainbow-text {
                background: linear-gradient(45deg, #ff0000, #ff8c00, #ffd700, #00ff00, #0080ff, #8000ff, #ff0080);
                background-size: 200% 200%;
                -webkit-background-clip: text;
                -webkit-text-fill-color: transparent;
                background-clip: text;
                animation: rainbow-animation 3s ease-in-out infinite;
            }
            @keyframes rainbow-animation {
                0% { background-position: 0% 50%; }
                50% { background-position: 100% 50%; }
                100% { background-position: 0% 50%; }
            }
        </style>
    </head>
    <body>
        <div class="container">
            <div class="header">
                <h1>Bacon<span class="rainbow-text">8</span> Password Reset</h1>
            </div>
            <div class="content">
                <p>Hi #{h(user.name || "there")},</p>
                <p>You recently requested to reset your password for your Bacon8 account. Click the button below to reset it:</p>
                <p style="text-align: center;">
                    <a href="#{h(reset_url)}" class="button">Reset Password</a>
                </p>
                <p><strong>This link expires in 1 hour.</strong></p>
                <p>If you did not request a password reset, please ignore this email or contact support if you have questions.</p>
                <p>Thanks,<br>The Bacon8 Team</p>
            </div>
            <div class="footer">
                <p>If you're having trouble clicking the button, copy and paste the URL below into your web browser:</p>
                <p style="word-break: break-all;">#{h(reset_url)}</p>
            </div>
        </div>
    </body>
    </html>
    """
  end

  defp password_reset_text_body(user, reset_url) do
    """
    Hi #{user.name || "there"},

    You recently requested to reset your password for your Bacon8 account.

    To reset your password, visit this link:
    #{reset_url}

    This link expires in 1 hour.

    If you did not request a password reset, please ignore this email or contact support if you have questions.

    Thanks,
    The Bacon8 Team

    If you're having trouble with the link, copy and paste it into your web browser.
    """
  end

  defp verification_html_body(user, verification_code) do
    code_html_body(
      "Verify Your Account",
      ~s(Welcome to Bacon<span class="rainbow-text">8</span>!),
      ["Hi #{h(user.name || "there")},", "Welcome to Bacon8! Please verify your email address by entering this code:"],
      verification_code,
      ["This code expires in 24 hours.", "If you didn't create an account, please ignore this email."]
    )
  end

  defp new_address_html_body(code) do
    code_html_body(
      "Confirm Your New Address",
      ~s(Your new Bacon<span class="rainbow-text">8</span> address),
      ["Hi there,", "Somebody asked to use this address for their Bacon8 account. If that was you, confirm it on your profile by entering this code:"],
      code,
      ["This code expires in 1 hour.", "If it wasn't you, please ignore this email: without the code, this address isn't used."]
    )
  end

  # `title`, `heading` and the paragraphs are HTML already
  defp code_html_body(title, heading, before, code, later) do
    """
    <!DOCTYPE html>
    <html>
    <head>
        <meta charset="utf-8">
        <title>#{title}</title>
        <style>
            body { font-family: Arial, sans-serif; line-height: 1.6; color: #333; }
            .container { max-width: 600px; margin: 0 auto; padding: 20px; }
            .header { background: #3B82F6; color: white; padding: 20px; text-align: center; }
            .content { padding: 30px 20px; background: #f9f9f9; }
            .code { font-size: 32px; font-weight: bold; color: #3B82F6; text-align: center; 
                    background: white; padding: 20px; border-radius: 8px; margin: 20px 0; 
                    border: 2px solid #3B82F6; letter-spacing: 4px; }
            .footer { padding: 20px; text-align: center; color: #666; font-size: 14px; }
            .rainbow-text {
                background: linear-gradient(45deg, #ff0000, #ff8c00, #ffd700, #00ff00, #0080ff, #8000ff, #ff0080);
                background-size: 200% 200%;
                -webkit-background-clip: text;
                -webkit-text-fill-color: transparent;
                background-clip: text;
                animation: rainbow-animation 3s ease-in-out infinite;
            }
        </style>
    </head>
    <body>
        <div class="container">
            <div class="header">
                <h1>#{heading}</h1>
            </div>
            <div class="content">
                #{paragraphs(before)}
                <div class="code">#{h(code)}</div>
                #{paragraphs(later)}
                <p>Thanks,<br>The Bacon8 Team</p>
            </div>
            <div class="footer">
                <p>Bacon8 - Your Gaming Platform</p>
            </div>
        </div>
    </body>
    </html>
    """
  end

  defp paragraphs(lines), do: Enum.map_join(lines, "\n                ", &"<p>#{&1}</p>")

  defp new_address_text_body(code) do
    """
    Hi there,

    Somebody asked to use this address for their Bacon8 account. If that was you, confirm it on your profile by entering this code:

    #{code}

    This code expires in 1 hour.

    If it wasn't you, please ignore this email: without the code, this address isn't used.

    Thanks,
    The Bacon8 Team
    """
  end

  defp verification_text_body(user, verification_code) do
    """
    Hi #{user.name || "there"},

    Welcome to Bacon8! Please verify your email address by entering this code:

    #{verification_code}

    This code expires in 24 hours.

    If you didn't create an account, please ignore this email.

    Thanks,
    The Bacon8 Team
    """
  end
end