// Keep each short answer visible in the HTML and link to release-pinned evidence.
export function questions(t) {
  return [
    {
      id: 'local', label: t('Offline use', '离线使用'),
      title: t('Does Latchphrase send my files to the cloud?', 'Latchphrase 会把文件上传到云端吗？'),
      answer: t(
        'No. Latchphrase 1.0.0 for the Mac App Store has no network permission in the editor or its helper. It needs no account or cloud sync. Opening a support link uses your browser. Pasting text into another app or sharing it with an MCP client puts that copy under the recipient’s control.',
        '不会。Latchphrase 1.0.0 的 Mac App Store 版中，编辑器和辅助进程均无联网权限。使用时无需注册或云同步。打开支持链接会调用浏览器。粘贴到其他应用或分享给 MCP 客户端后，接收方可自行处理收到的副本。'),
      source: 'spec/security.md', reference: t('Security model', '安全模型'), route: 'privacy/#app'
    },
    {
      id: 'storage', label: t('Storage', '项目加密'),
      title: t('How does Latchphrase encrypt my notes on Mac?', 'Mac 上的笔记是怎样加密保存的？'),
      answer: t(
        'Each project has a random 256-bit key. Argon2id derives a second key from the password using 64 MiB of memory, three passes and one lane. That key protects the project key. AES-GCM authenticates and encrypts each file and the private manifest, including internal filenames. A visible project name or password hint remains readable while locked.',
        '每个项目都有一把随机的 256 位密钥。Argon2id 用 64 MiB 内存、3 次迭代和 1 路并行从密码派生另一把密钥，保护项目密钥。保存时，AES-GCM 对文件和包含内部文件名的私有清单进行加密和认证。选择公开的项目名和密码提示在锁定时仍可见。'),
      source: 'spec/storage.md', reference: t('Storage format', '存储格式'), route: 'guide/#start'
    },
    {
      id: 'import', label: t('Originals', '原文件'),
      title: t('Does importing a folder encrypt the originals?', '导入文件夹后，原文件也会被加密吗？'),
      answer: t(
        'No. Import creates an encrypted copy in the app’s sandbox. For example, a Markdown file imported from Downloads stays readable in Downloads and may also exist in a backup. Check that you can reopen the encrypted copy before deciding how to handle the originals. Version 1.0.0 supports up to 32 MiB per file and 128 MiB of project plaintext.',
        '不会。导入会在应用沙盒内创建加密副本。比如从「下载」导入一篇 Markdown，原文仍能在「下载」里打开，备份中也可能有副本。请先确认加密项目能正常解锁并读回文件，再决定如何处理原件。1.0.0 每个文件上限为 32 MiB，项目明文合计上限为 128 MiB。'),
      source: 'spec/storage.md#format-limits-and-validation', reference: t('Import limits', '导入限制'), route: 'support/#save'
    },
    {
      id: 'clipboard', label: t('Clipboard', '剪贴板'),
      title: t('Can someone who intercepts a message read encrypted clipboard text?', '截获聊天消息的人能读到加密剪贴板的内容吗？'),
      answer: t(
        'Ciphertext alone does not include the key in separate-key mode. Press ⇧⌘C, paste the AES-256-GCM message first, then send its key through a different trusted channel. Anyone who obtains both parts can decrypt the text. A clipboard history tool may retain both. Ordinary copy exposes plaintext, and including a key in the same message only obscures it.',
        '在密钥分开发送模式下，单独截获的密文不含密钥。按 ⇧⌘C，先粘贴 AES-256-GCM 密文，再用另一条可信渠道传递密钥。拿到两部分的人都能解密。剪贴板历史工具可能同时保存两者。普通复制会暴露明文，把密钥放进同一条消息也只起到混淆作用。'),
      source: 'Sources/ContentTools/ChatEnvelope.swift', reference: t('Message format', '消息格式'), route: 'guide/#copy'
    },
    {
      id: 'mcp', label: t('MCP access', 'Agent 访问'),
      title: t('Can an AI agent browse my files over MCP?', 'AI Agent 能通过 MCP 浏览整个项目吗？'),
      answer: t(
        'No. The local Model Context Protocol (MCP) tools expose one approved text snapshot, up to 256 KiB. Pair with the eight-digit code, check every preview page, then allow one read within 30, 60 or 180 seconds. Revoke before the read to cancel it. Renaming symbols can leave secrets in strings or comments. A client that has read the text can store it or send it to an online model.',
        '不能。本机模型上下文协议（MCP）工具只提供一份经你核对的文本快照，最多 256 KiB。通过八位码配对，逐页预览，再授权在 30、60 或 180 秒内读取一次。读取前可以撤销。替换变量名后，字符串或注释仍可能包含秘密。客户端收到明文后可能保存它，或将它发给在线模型。'),
      source: 'spec/agent-access.md', reference: t('Agent access protocol', 'Agent 访问协议'), route: 'guide/#agent'
    },
    {
      id: 'backup', label: t('Recovery', '备份恢复'),
      title: t('How do I move an encrypted project to another Mac?', '怎样把加密项目迁移到另一台 Mac？'),
      answer: t(
        'Export a .latchpkg with its own password. The package uses a fresh key and leaves out the local password hint and public name. Import it on the other Mac, set a new local password and verify the files. Keep the original until you have tested the copy. Touch ID on the old Mac cannot restore a forgotten export password.',
        '为导出的 .latchpkg 设置独立密码。加密包使用新密钥，不带本地密码提示和公开名称。在另一台 Mac 上导入，设置新的本机密码，再核对文件。确认副本可用前请保留原项目。旧 Mac 的触控 ID 无法找回导出密码。'),
      source: 'spec/storage.md#import-and-export', reference: t('Portable format', '便携加密包格式'), route: 'guide/#backup'
    },
    {
      id: 'download', label: t('Installation', '安装'),
      title: t('Where can I download the official Mac app?', '在哪里下载官方 Mac 版？'),
      answer: t(
        'Use the Mac App Store once Latchphrase is available in your region. Version 1.0.0 was submitted for review on December 14, 2026 for Apple silicon and macOS 26 or later. It launches free and may become paid later. GitHub provides MIT-licensed source code for developers to build locally. We do not distribute unofficial installers.',
        '请在所在地区上架后通过 Mac App Store 下载。1.0.0 已于 2026 年 12 月 14 日提交审核，适用于配备 Apple 芯片、运行 macOS 26 或更新版本的 Mac。首发免费，未来可能收费。GitHub 提供 MIT 许可的源码，有开发经验的用户可以自行编译。我们不提供未认证的安装包。'),
      source: 'CONTRIBUTING.md', reference: t('Distribution terms', '发行与贡献约定'), route: 'support/#distribution'
    }
  ];
}
