defmodule Bacon8.EmailsTest do
  # The letters the site sends: who they go to, what they carry, and what of them is kept.
  use Bacon8.DataCase, async: false

  alias Bacon8.{Email, EmailLogging, Emails}
  alias Bacon8.EmailLogging.TelemetryHandler

  @person %{email: "ann@example.com", name: "Ann"}

  test "the reset letter goes to its owner with the link, in both its forms" do
    mail = Emails.password_reset_email(@person, "https://x.test/reset-password?token=abc")
    assert mail.to == [{"", "ann@example.com"}]
    assert mail.subject =~ "Reset"

    for body <- [mail.html_body, mail.text_body] do
      assert body =~ "https://x.test/reset-password?token=abc"
      assert body =~ "Ann"
      assert body =~ "1 hour"
    end
  end

  test "the letter to a new address has the code and nothing a person typed, for it may reach a stranger" do
    mail = Emails.new_address_email("new@example.com", "246810")
    assert mail.to == [{"", "new@example.com"}]
    assert mail.subject =~ "new Bacon8 address"

    for body <- [mail.html_body, mail.text_body] do
      assert body =~ "246810"
      assert body =~ "1 hour"
      refute TelemetryHandler.without_keys(body) =~ "246810"
    end
  end

  test "somebody without a name is greeted all the same" do
    for mail <- [Emails.password_reset_email(%{@person | name: nil}, "u"), Emails.verification_email(%{@person | name: nil}, "1")],
        body <- [mail.html_body, mail.text_body],
        do: assert(body =~ "Hi there")
  end

  test "a name is text, not markup: nobody writes their own letter in our name" do
    evil = %{@person | name: ~s(<a href="https://evil.test">Click here</a>)}

    for mail <- [Emails.password_reset_email(evil, "u"), Emails.verification_email(evil, "123456")] do
      refute mail.html_body =~ ~s(<a href="https://evil.test")
      assert mail.html_body =~ "&lt;a href="
    end
  end

  test "asking for a reset sends the letter; without a token there is nothing to send" do
    user = user_fixture()
    assert {:error, _} = Email.send_password_reset_email(%{user | password_reset_token: nil})
    mailer = Application.get_env(:bacon8, Bacon8.Mailer)
    Application.put_env(:bacon8, Bacon8.Mailer, adapter: Swoosh.Adapters.Test)
    Application.put_env(:swoosh, :shared_test_process, self())

    on_exit(fn ->
      Application.delete_env(:swoosh, :shared_test_process)
      Application.put_env(:bacon8, Bacon8.Mailer, mailer)
    end)

    assert {:ok, _} = Email.send_password_reset_email(%{user | password_reset_token: "tok-1"})
    assert_receive {:email, mail}, 2_000
    assert mail.text_body =~ "/reset-password?token=tok-1"
    assert {:ok, _} = Email.send_verification_email(user, "246810")
    assert_receive {:email, mail}, 2_000
    assert mail.text_body =~ "246810"
  end

  test "the log keeps the letter, not what opens the account" do
    for body <- [Emails.password_reset_email(@person, "https://x.test/reset-password?token=s3cret-_x").html_body,
                 Emails.password_reset_email(@person, "https://x.test/reset-password?token=s3cret-_x").text_body] do
      kept = TelemetryHandler.without_keys(body)
      refute kept =~ "s3cret"
      assert kept =~ "/reset-password?token=[not kept]"
      assert kept =~ "expires in 1 hour"
    end

    mail = Emails.verification_email(@person, "246810")
    for body <- [mail.html_body, mail.text_body], do: refute(TelemetryHandler.without_keys(body) =~ "246810")
    assert TelemetryHandler.without_keys(nil) == nil
  end

  test "the log: newest first, and never without an address" do
    {:ok, _} = EmailLogging.create_email_log(%{to: "a@x.test", subject: "Old", status: "sent", sent_at: ~U[2026-01-01 00:00:00Z]})
    {:ok, new} = EmailLogging.create_email_log(%{to: "b@x.test", subject: "New", status: "failed", error: "no", sent_at: ~U[2026-02-01 00:00:00Z]})
    # only these two: a mail another test sent in the background may be logged meanwhile
    logged = for %{to: to, subject: subject} <- EmailLogging.list_email_logs(), to in ["a@x.test", "b@x.test"], do: subject
    assert logged == ["New", "Old"]
    assert EmailLogging.get_email_log!(new.id).error == "no"
    assert {:error, _} = EmailLogging.create_email_log(%{subject: "x", status: "sent"})
  end
end
