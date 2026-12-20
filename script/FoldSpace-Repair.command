#!/bin/zsh -f
# 仅适用于 FoldSpace 1.0.0 双架构发行包。
emulate -L zsh
readonly app='/Applications/FoldSpace.app'
readonly plist="$app/Contents/Info.plist"
readonly requirement='identifier "com.foldspace.desktop" and (cdhash H"178091d11f80dffe6fb4596ecc080d805899dc59" or cdhash H"8a27cb52f22b6cd704f57a973108771221609da6")'

stop_before_reset() {
    print -u2 -r -- "$1 未重置任何权限。"
    exit 1
}

verify_installation() {
    [[ -d "$app" && ! -L "$app" && -x "$app/Contents/MacOS/FoldSpace" ]] ||
        stop_before_reset "未找到安装在 $app 的应用。"
    [[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$plist")" == 'com.foldspace.desktop' &&
       "$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$plist")" == '1.0.0' ]] ||
        stop_before_reset '应用标识或版本不匹配。'
    /usr/bin/codesign --verify --strict --deep -R="$requirement" "$app" ||
        stop_before_reset '签名无效或并非此工具对应的 1.0.0 版本。'
    /usr/bin/pgrep -x FoldSpace >/dev/null
    case $? in
        0) stop_before_reset '请点菜单栏的分屏图标，选择“退出 FoldSpace”，退出所有副本后再运行此工具。' ;;
        1) ;;
        *) stop_before_reset '无法确认 FoldSpace 是否已退出。' ;;
    esac
}

print 'FoldSpace 1.0.0 辅助功能权限修复'
[[ -t 0 && -t 1 && $EUID -ne 0 ]] || stop_before_reset '请使用当前登录用户双击此文件。'
verify_installation
print '只会清除 FoldSpace 的辅助功能授权记录，再打开原应用。需要你重新授权。'
print '不会替换应用，也不会更改其他应用的权限。'
trap 'print "\n已取消，未重置任何权限。"; exit 0' INT
printf '确认请键入 RESET 并按回车，其他输入均取消。 > '
if ! IFS= read -r answer || [[ "$answer" != RESET ]]; then
    print '已取消，未重置任何权限。'
    exit 0
fi
verify_installation
trap - INT

if ! /usr/bin/tccutil reset Accessibility com.foldspace.desktop; then
    print -u2 '系统未能完成重置。请检查上方错误，应用未重新打开。'
    exit 1
fi
print '已重置 FoldSpace 的辅助功能授权记录。'
if ! /usr/bin/open "$app"; then
    print -u2 -r -- "无法自动打开，请手动打开 $app 后按下列步骤操作。"
fi
print '1. 在 FoldSpace 欢迎页点“继续”，再点“打开系统设置”。'
print '2. 在“隐私与安全性 → 辅助功能”中开启 FoldSpace。若无此项，点“＋”并选择 /Applications/FoldSpace.app。'
print '3. 返回 FoldSpace，等待显示“已获得辅助功能权限”，再点“开启自动平铺”。'
