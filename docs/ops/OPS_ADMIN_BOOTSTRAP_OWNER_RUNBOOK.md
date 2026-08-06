# Runbook: 最初のオーナーと 2 人目を用意する（OPS-8）

> **この手順は Ops の画面からは行えない。**
> Ops は「オーナーとして直接招待する」機能を持たない。
>
> **本番未実施。**

このファイルに **service_role / 実メールアドレス / Token /
実 Project ID / 実 URL を書かないこと。**

---

## なぜ必要か

- Ops からは **owner を直接招待できない**
  （通常 Role で招待 → 二者承認で昇格、が正規の経路）
- 二者承認には **オーナーが 2 名以上**必要
- **最後の Active Owner は無効化も降格もできない**
- オーナーが 1 名しかいない状態でその人が MFA を失うと、
  誰も復旧できなくなる

したがって、**オーナーは常に 2 名以上**を維持する。

---

## 1. 最初のオーナー（1 人目）

Supabase Dashboard / SQL Editor で行う。**Ops からは行わない。**

1. Supabase Auth に対象のユーザーを作る（招待またはサインアップ）
2. 対象が **TOTP（MFA）を登録**する
   - Ops の `/mfa` から登録できる
   - **AAL2 でないと管理系 RPC はすべて拒否される**
3. SQL Editor で `admin_users` に行を入れる

```sql
-- 値はプレースホルダ。実際の UUID / 表示名に置き換えて実行する。
insert into public.admin_users (user_id, role, is_active, display_name)
values ('<auth.users.id>', 'owner', true, '<表示名>')
on conflict (user_id) do update
  set role = 'owner', is_active = true;
```

4. Ops にログインし、`/settings` が開けることを確認する

---

## 2. 2 人目のオーナー（推奨経路）

1 人目ができたら、以降は Ops の正規経路を使う。

1. `/settings/admins/invitations` で、**通常 Role**（例 `operations_admin`）
   として招待する
2. 対象が招待を受諾し、**TOTP を登録**する
3. `/settings/admins/:adminId` で「変更後の Role = オーナー」を選ぶ
   → 二者承認の申請になる
4. **別の管理者**が承認する
5. 「実行」でオーナーへ昇格する

ここで問題になるのは、**owner が 1 名しかいない間は
`admin.manage` を持つ人が 1 人しかいないため、承認者がいない**こと。

そのため、初回だけは §3 の手順で 2 人目を直接投入する。

---

## 3. 2 人目を直接投入する（初回のみ）

§1 と同じ手順を、2 人目のユーザーに対して行う。

- Auth ユーザーを作る
- **TOTP を登録してもらう**
- SQL Editor で `admin_users` に `owner` として入れる

これは**初回のみの例外**。
3 人目以降は必ず Ops の二者承認経路を使う。

---

## 4. 投入後に必ず確認すること

- `/settings` の「有効なオーナー」が **2 以上**
- 両方の `MFA` が `確認済み`
  （`mfa_verified` は AAL2 で Ops を開いたときに立つ）
- `/settings/permissions` で owner に
  `admin.read` / `admin.manage` / `admin.access_review` が付いている
- 片方を無効化しようとしても止められないこと
  （**2 名いれば止められない = 正常**。1 名だと
  `OPS_ADMIN_LAST_OWNER_PROTECTED` になる）

---

## 5. やらないこと

- **service_role を Ops や Git に置かない**
- **owner を直接招待する機能を作らない**
- **Ops から `admin_users` へ直接 INSERT / UPDATE できるようにしない**
- Auth User を削除して管理者を「消す」こと
  （無効化は `OPS_ADMIN_DISABLE_RUNBOOK.md`）

---

## 6. Break-glass との関係

Break-glass アカウント（`docs/ops/ARCHITECTURE.md` 参照）は、
Ops が完全に使えなくなったときの最後の手段。
通常のオーナー追加はこの Runbook の §2 を使う。
