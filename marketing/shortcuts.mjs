// Each row uses the same chords in both languages. Context distinguishes reused keys.
const groups = [
  ['Library and projects', '资料库与项目', [
    ['⌘N', 'Create a project in the library or a file in a project', '在资料库新建项目，在项目中新建文件'],
    ['⌘O', 'Import from the library, including an encrypted package', '在资料库导入文件或打开加密包'],
    ['⇧⌘I', 'Import while a project is open', '打开项目时导入'],
    ['⌘S', 'Save and encrypt', '加密保存'],
    ['⌥⌘E', 'Export an encrypted package', '导出加密包'],
    ['⇧⌘L', 'Lock the project', '锁定当前项目']
  ]],
  ['Files and tabs', '文件与标签页', [
    ['⌘P / ⌘O', 'Quick Open in an unlocked project', '在已解锁的项目内快速打开'],
    ['⌃G', 'Go to line and column', '跳转到行和列'],
    ['⇧⌘.', 'Browse the containing folder', '浏览同级文件'],
    ['⇧⌘E', 'Focus the file tree', '聚焦文件树'],
    ['⌘B', 'Toggle the sidebar', '显示或隐藏侧边栏'],
    ['F2', 'Rename the focused tree item', '重命名文件树中选中的项目'],
    ['⇧⌘[ / ⇧⌘]', 'Previous or next tab', '上一个或下一个标签页'],
    ['⌃⇧Tab / ⌃Tab', 'Previous or next tab in the workspace', '在工作区中切换到上一个或下一个标签页'],
    ['⌘W / ⌥⌘W', 'Close the active workspace tab', '关闭工作区当前标签页']
  ]],
  ['Search and editing', '搜索与编辑', [
    ['⇧⌘F', 'Search across files', '跨文件搜索'],
    ['⌘F / ⌥⌘F', 'Find or replace in text', '在文本中查找或替换'],
    ['⌘G / ⇧⌘G', 'Next or previous match', '下一处或上一处匹配'],
    ['⌘L', 'Select the current line', '选择整行'],
    ['⌥↑ / ⌥↓', 'Move lines up or down', '向上或向下移动行'],
    ['⇧⌥↑ / ⇧⌥↓', 'Duplicate lines above or below', '向上或向下复制行'],
    ['⌘] / ⌘[', 'Indent or outdent lines', '增加或减少缩进'],
    ['Tab / ⇧Tab', 'Indent or outdent selected lines', '增加或减少选中行的缩进'],
    ['⌥Z', 'Toggle line wrapping', '切换自动换行'],
    ['⌘+ / ⌘− / ⌘0', 'Enlarge, reduce or reset text size', '增大、减小或还原字号']
  ]],
  ['Sharing', '分享', [
    ['⇧⌘C', 'Encrypt the exact selection', '加密所选文字'],
    ['⇧⌘P', 'Add whole lines to the selection list', '将选区所在的整行加入选择清单'],
    ['⌃⌥⌘A', 'Open Agent access', '打开 Agent 访问']
  ]]
];

export const shortcutCount = groups.reduce((sum, group) => sum + group[2].length, 0);

export function shortcutTables(t) {
  return '<p>' + t(
    '⌘ Command　⌥ Option　⌃ Control　⇧ Shift. A slash separates alternatives or actions in the order listed.',
    '⌘ Command　⌥ Option　⌃ Control　⇧ Shift。斜杠分隔可替换的按键，或与左侧操作按顺序对应。'
  ) + '</p>' + groups.map(([en, zh, rows]) =>
    '<table><caption>' + t(en, zh) + '</caption><tbody>' +
    rows.map(([keys, english, chinese]) =>
      '<tr><th scope="row">' + t(english, chinese) + '</th><td><kbd>' + keys + '</kbd></td></tr>'
    ).join('') + '</tbody></table>'
  ).join('');
}
