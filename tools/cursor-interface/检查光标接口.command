#!/bin/zsh -f
setopt pipefail
umask 077
script_dir=${0:A:h}

summarize_log() {
    /usr/bin/awk '
        NR == 1 { print $0 }
        /System \| macOS=/ { print $0 }
        /Full-frame probe \| stage=complete/ { probe=$0 }
        /=== APPLYING CAPE \(/ { apply=$0; arrow=ibeam=summary=reason="" }
        apply && /Full-frame fallback \|/ && !reason { reason=$0 }
        apply && /WindowServer readback \| cursor=com.apple.coregraphics.Arrow status=/ { arrow=$0 }
        apply && /WindowServer readback \| cursor=com.apple.coregraphics.IBeam status=/ { ibeam=$0 }
        apply && /Long animations \(capability\):|Long animations applied:/ { summary=$0 }
        apply && /path=CoreGraphics-fallback .*status=success/ { reason=$0 }
        END {
            if (probe) print probe
            if (apply) print apply
            if (reason) print reason
            if (arrow) print arrow
            if (ibeam) print ibeam
            if (summary) print summary
            if (!apply) print "此进程日志没有主题应用记录。"
            else if (!summary) print "最后一次应用缺少完整帧统计。"
        }'
}

offline_report() {
    local source_file=${1:A} member listing found=0
    if [[ ! -r $source_file || ! -f $source_file ]]; then
        print -u2 "无法读取文件 $source_file"
        return 2
    fi
    print "历史记录（每个进程最后一次应用）"
    if [[ $source_file == *.log ]]; then
        summarize_log < "$source_file"
        return
    fi
    listing=$(/usr/bin/unzip -Z1 "$source_file") || return 2
    for member in "${(@f)listing}"; do
        # Only stream Mousecape export members with literal, predictable names.
        [[ $member =~ '^(Mousecape Logs/)?Mousecape(Helper)?-[0-9]+-[A-Za-z0-9]+\.log$' ]] || continue
        found=1
        print -r -- "── $member"
        /usr/bin/unzip -p "$source_file" "$member" | summarize_log || return 2
    done
    if (( ! found )); then
        print -u2 "压缩包里没有找到 Mousecape 导出的进程日志。"
        return 2
    fi
    return 0
}

live_report() {
    local probe="$script_dir/cursor-interface" core="$script_dir/../../Mousecape/mousecloak"
    local -a app_logs
    print "实时接口检查  macOS $(/usr/bin/sw_vers -productVersion) ($(/usr/bin/sw_vers -buildVersion))  $(/usr/bin/uname -m)"
    if [[ ! -x $probe ]]; then
        if [[ ! -f $core/NativeCursorBridge.m || ! -f $script_dir/cursor-interface.m ]]; then
            print -u2 "找不到可执行的 cursor-interface。请完整解压诊断包，保留它与脚本的相对位置。"
            return 2
        fi
        probe="$build_dir/cursor-interface"
        /usr/bin/xcrun clang -fobjc-arc -I "$core" "$script_dir/cursor-interface.m" \
            "$core/NativeCursorBridge.m" -framework Cocoa -framework CoreGraphics -o "$probe" || return 2
    fi
    "$probe"
    local live_status=$?
    if (( live_status )); then
        print "实时检查未完整通过（进程退出码 $live_status）。如显示 windowserver=unavailable，请在已登录桌面的终端中运行。"
    fi
    app_logs=("$HOME"/Library/Logs/Mousecape/Mousecape-*.log(N.om))
    if (( ${#app_logs} )); then
        print "── 最近写入的 Mousecape 主程序日志（历史记录）"
        summarize_log < "$app_logs[1]"
    fi
    return "$live_status"
}

if (( $# != 0 )) && [[ $# != 2 || $1 != --logs ]]; then
    print -u2 "用法  zsh 检查光标接口.command [--logs 日志.zip或单个.log]"
    exit 2
fi
build_dir=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/mousecape-check.XXXXXXXX") || exit 2
trap '/bin/rm -f "$build_dir/cursor-interface"; /bin/rmdir "$build_dir" 2>/dev/null || true' EXIT
report_name="Mousecape-接口报告-$(/bin/date +%Y%m%d-%H%M%S)-$$.txt"
report="$script_dir/$report_name"
if ! (setopt noclobber; : > "$report") 2>/dev/null; then
    report="$build_dir/$report_name"
fi
{
    print "检查时间 UTC $(/bin/date -u +%FT%TZ)"
    if (( $# )); then offline_report "$2"; else live_report; fi
} 2>&1 | /usr/bin/tee -a "$report"
result=$?
print -r -- "报告文件  $report"
exit "$result"
