defmodule Bacon8.Accounts.EmailChangeTest do
  # A new address counts only once the code mailed to it was typed in. Until then nothing about the account changes.
  use Bacon8.DataCase, async: false

  import Bacon8.LiveHelpers, only: [verified: 1, letters_here: 0, code_from_letter: 1]

  alias Bacon8.Accounts
  alias Bacon8.Accounts.{EmailChange, Google, User}

  @password "a-Long-password-1"

  setup do
    letters_here()
    Bacon8.Accounts.RateLimit.reset_all_limits()
    old = "old#{System.unique_integer([:positive])}@example.com"
    %{me: verified(email: old, confirmed_email: old, password_hash: Pbkdf2.hash_pwd_salt(@password)), new: "new#{System.unique_integer([:positive])}@example.com"}
  end

  defp now(user), do: Repo.get!(User, user.id)
  defp other_than(code), do: code |> String.to_integer() |> Kernel.+(1) |> rem(1_000_000) |> Integer.to_string() |> String.pad_leading(6, "0")
  defp older(user, minutes), do: Repo.update!(change(user, new_email_sent_at: DateTime.utc_now() |> DateTime.add(-minutes, :minute) |> DateTime.truncate(:second)))

  test "the address waits, and the account keeps its own, until the code is typed in", %{me: me, new: new} do
    assert {:ok, waiting} = EmailChange.start(me, "  #{String.upcase(new)} ")
    code = code_from_letter(new)
    assert %{email: old, confirmed_email: old, new_email: ^new} = waiting
    assert old == me.email
    assert {:ok, _} = Accounts.authenticate_user_secure(me.email, @password)
    assert {:error, :invalid_credentials} = Accounts.authenticate_user_secure(new, @password)
    refute waiting.new_email_code =~ code

    assert {:ok, changed} = EmailChange.confirm(waiting, " #{String.slice(code, 0, 3)} #{String.slice(code, 3, 3)}", @password)
    assert %{email: ^new, confirmed_email: ^new, new_email: nil, new_email_code: nil, new_email_sent_at: nil, new_email_tries: 0} = changed
    assert changed.session_version == me.session_version
    assert {:ok, _} = Accounts.authenticate_user_secure(new, @password)
    assert {:error, :invalid_credentials} = Accounts.authenticate_user_secure(me.email, @password)
    # used up
    assert {:error, "No new address is waiting" <> _} = EmailChange.confirm(changed, code, @password)
  end

  test "the code alone isn't enough: the password too, and a wrong one is a try", %{me: me, new: new} do
    {:ok, me} = EmailChange.start(me, new)
    code = code_from_letter(new)
    assert {:error, "That isn't your password. Tries left: 4."} = EmailChange.confirm(me, code, "")
    for left <- 3..1//-1, do: assert(EmailChange.confirm(me, code, "guess #{left}") == {:error, "That isn't your password. Tries left: #{left}."})
    assert {:error, "That isn't your password, and it was the last try. Send a new code."} = EmailChange.confirm(me, code, "guess")
    assert {:error, "Too many wrong codes" <> _} = EmailChange.confirm(me, code, @password)
    assert now(me).email == me.email
    # somebody who signs in with Google has a password nobody knows, until they choose one by mail
    {:ok, waiting} = EmailChange.start(now(me), "g" <> new)
    code = code_from_letter("g" <> new)
    waiting = Repo.update!(change(waiting, password_hash: Pbkdf2.hash_pwd_salt("nobody knows this"), google_sub: "sub-9"))
    assert {:error, "That isn't your password" <> _} = EmailChange.confirm(waiting, code, @password)
  end

  test "the old address is told once it is done, not before", %{me: me, new: new} do
    {:ok, me} = EmailChange.start(me, new)
    code = code_from_letter(new)
    refute_receive {:email, _}, 100
    {:ok, _} = EmailChange.confirm(me, code, @password)
    old = me.email
    assert_receive {:email, %{to: [{_, ^old}], text_body: text}}, 2_000
    assert text =~ "n***@example.com"
    refute text =~ new
  end

  test "no other way of saving a profile changes the address", %{me: me, new: new} do
    assert {:ok, _} = Accounts.update_user_profile(me, %{"name" => "Ada", "email" => new, "new_email" => new, "confirmed_email" => new})
    assert %{name: "Ada", email: email, confirmed_email: email, new_email: nil} = now(me)
    assert email == me.email
  end

  test "five tries, however they are sent, then a new code is needed", %{me: me, new: new} do
    {:ok, me} = EmailChange.start(me, new)
    code = code_from_letter(new)
    assert {:error, "That isn't the code. Tries left: 4."} = EmailChange.confirm(me, other_than(code), @password)
    assert {:error, _} = EmailChange.confirm(me, "", @password)

    answers = 1..8 |> Enum.map(fn _ -> Task.async(fn -> EmailChange.confirm(me, other_than(code), @password) end) end) |> Task.await_many()
    assert Enum.count(answers, &match?({:error, "That isn't the code" <> _}, &1)) == 3
    assert {:error, "Too many wrong codes" <> _} = EmailChange.confirm(me, code, @password)
    assert now(me).email == me.email

    {:ok, me} = EmailChange.start(me, new)
    fresh = code_from_letter(new)
    if fresh != code, do: assert({:error, _} = EmailChange.confirm(me, code, @password))
    assert {:ok, %{email: ^new}} = EmailChange.confirm(me, fresh, @password)
  end

  test "a code is good for an hour", %{me: me, new: new} do
    {:ok, me} = EmailChange.start(me, new)
    code = code_from_letter(new)
    assert {:error, "That code is more than an hour old" <> _} = me |> older(61) |> EmailChange.confirm(code, @password)
    assert {:ok, _} = me |> now() |> older(58) |> EmailChange.confirm(code, @password)
  end

  test "a code is for one account and one address", %{me: me, new: new} do
    someone = verified(password_hash: Pbkdf2.hash_pwd_salt(@password))
    {:ok, me} = EmailChange.start(me, new)
    code = code_from_letter(new)
    {:ok, someone} = EmailChange.start(someone, new)
    theirs = code_from_letter(new)
    if theirs != code, do: assert({:error, _} = EmailChange.confirm(someone, code, @password))

    # another address in place of the first: the first one's code is worth nothing
    {:ok, me} = EmailChange.start(me, "x" <> new)
    second = code_from_letter("x" <> new)
    if second != code, do: assert({:error, _} = EmailChange.confirm(me, code, @password))
    assert {:ok, %{email: "xnew" <> _}} = EmailChange.confirm(me, second, @password)
  end

  test "an address somebody has is refused, before the letter and after it", %{me: me, new: new} do
    other = verified(email: "Someone.#{System.unique_integer([:positive])}@Example.com")
    assert {:error, "An account with this email address already exists."} = EmailChange.start(me, String.downcase(other.email))
    refute_receive {:email, _}, 100

    # two wait for one address: the first to type its code in has it
    someone = verified(password_hash: Pbkdf2.hash_pwd_salt(@password))
    {:ok, me} = EmailChange.start(me, new)
    mine = code_from_letter(new)
    {:ok, someone} = EmailChange.start(someone, new)
    theirs = code_from_letter(new)
    assert {:ok, %{email: ^new}} = EmailChange.confirm(someone, theirs, @password)
    assert {:error, "Another account has this address now."} = EmailChange.confirm(me, mine, @password)
    assert now(me).email == me.email
  end

  test "what isn't an address, and one's own, send nothing", %{me: me} do
    for bad <- ["", "   ", nil, "nobody", "a@b", "a b@example.com", "a@example.com\nBcc: b@example.com", String.duplicate("a", 250) <> "@example.com"] do
      assert {:error, message} = EmailChange.start(me, bad)
      assert is_binary(message)
    end

    assert EmailChange.start(me, String.upcase(me.email)) == :same
    old_style = verified(email: "Mixed.Case#{System.unique_integer([:positive])}@Example.com")
    assert EmailChange.start(old_style, old_style.email) == :same
    refute_receive {:email, _}, 100
  end

  test "three letters an hour for an account, and to an address", %{me: me, new: new} do
    for _ <- 1..3, do: assert({:ok, _} = EmailChange.start(me, new))
    assert {:error, "Too many codes" <> _} = EmailChange.start(me, new)
    assert {:error, "Too many codes" <> _} = EmailChange.start(me, "x" <> new)
    assert {:error, "Too many codes" <> _} = EmailChange.start(verified(%{}), new)
    assert {:ok, _} = EmailChange.start(verified(%{}), "x" <> new)
  end

  test "the waiting address can be forgotten, and the code with it", %{me: me, new: new} do
    {:ok, waiting} = EmailChange.start(me, new)
    code = code_from_letter(new)
    assert %{new_email: nil, new_email_code: nil} = cancelled = EmailChange.cancel(waiting)
    assert cancelled.email == me.email
    assert {:error, _} = EmailChange.confirm(waiting, code, @password)
  end

  test "a reset link in the old mailbox stops working", %{me: me, new: new} do
    me = Repo.update!(User.password_reset_changeset(me, %{password_reset_token: "in-the-old-mailbox"}))
    {:ok, me} = EmailChange.start(me, new)
    assert Accounts.get_user_by_reset_token("in-the-old-mailbox")
    {:ok, _} = EmailChange.confirm(me, code_from_letter(new), @password)
    refute Accounts.get_user_by_reset_token("in-the-old-mailbox")
  end

  test "Google ties an account to its address only once that is confirmed", %{me: me} do
    gmail = "someone#{System.unique_integer([:positive])}@gmail.com"
    who = %{sub: "sub-1", email: gmail, name: "S", trusted: true}
    {:ok, me} = EmailChange.start(me, gmail)
    assert Google.account(who) == :new
    {:ok, me} = EmailChange.confirm(me, code_from_letter(gmail), @password)
    assert {:link, %{id: id}} = Google.account(who)
    assert id == me.id
  end

  test "an account from before, whose address was never confirmed, stays as it is and can change it", %{new: new} do
    before = verified(email: "typed#{System.unique_integer([:positive])}@example.com", confirmed_email: "first@example.com", password_hash: Pbkdf2.hash_pwd_salt(@password))
    assert {:ok, _} = Accounts.authenticate_user_secure(before.email, @password)
    {:ok, before} = EmailChange.start(before, new)
    assert {:ok, %{email: ^new, confirmed_email: ^new}} = EmailChange.confirm(before, code_from_letter(new), @password)
  end

  test "nothing of it is left on a deleted account that is kept for its purchases", %{me: me, new: new} do
    {:ok, me} = EmailChange.start(me, new)
    Application.put_env(:bacon8, :fixture_retains, [me.id])
    on_exit(fn -> Application.delete_env(:bacon8, :fixture_retains) end)
    assert {:ok, _} = Accounts.delete_user(me)
    assert %{email: "deleted-" <> _, new_email: nil, new_email_code: nil, new_email_sent_at: nil} = now(me)
  end
end
