import Foundation

/// Encerra uma CLI e tudo o que ela abriu (docs/arquitetura.md, seção 4).
public enum ProcessTree {
    /// O PID pode ser reaproveitado pelo sistema; o horário de início desfaz a dúvida.
    struct Member: Hashable {
        let pid: pid_t
        let parent: pid_t
        let started: Int
    }

    private static func snapshot() -> [pid_t: Member] {
        var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var size = 0
        guard sysctl(&query, 3, nil, &size, nil, 0) == 0 else { return [:] }
        // Folga para processos que nasçam entre as duas chamadas.
        size += 64 * MemoryLayout<kinfo_proc>.stride
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride)
        guard sysctl(&query, 3, &list, &size, nil, 0) == 0 else { return [:] }

        var result: [pid_t: Member] = [:]
        for info in list.prefix(size / MemoryLayout<kinfo_proc>.stride) where info.kp_proc.p_stat != SZOMB {
            let pid = info.kp_proc.p_pid
            result[pid] = Member(pid: pid, parent: info.kp_eproc.e_ppid, started: info.kp_proc.p_un.__p_starttime.tv_sec)
        }
        return result
    }

    /// Os descendentes e todos da sessão aberta pelo terminal, mesmo que o pai já tenha saído.
    static func members(of root: pid_t) -> Set<Member> {
        let all = snapshot()
        let children = Dictionary(grouping: all.values, by: \.parent)
        var found = Set(all.values.filter { $0.pid == root || getsid($0.pid) == root })
        found = found.filter { $0.pid != getpid() }
        var pending = found.map(\.pid)
        while let pid = pending.popLast() {
            for child in children[pid] ?? [] where found.insert(child).inserted {
                pending.append(child.pid)
            }
        }
        return found
    }

    private static func alive(_ members: Set<Member>) -> Set<Member> {
        let all = snapshot()
        return members.filter { all[$0.pid]?.started == $0.started }
    }

    /// `SIGHUP` em todos, espera até `grace` e `SIGKILL` no que sobrar.
    public static func terminate(_ root: pid_t, grace: Duration = .seconds(3)) async {
        // 0 e negativos atingiriam o próprio app ou o sistema inteiro.
        guard root > 1, root != getpid() else { return }
        // Anotados antes: quando o pai morre, o filho deixa de ser descendente.
        var targets = members(of: root)
        guard !targets.isEmpty else { return }
        for target in targets { kill(target.pid, SIGHUP) }

        let deadline = ContinuousClock.now + grace
        while !alive(targets).isEmpty, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        targets.formUnion(members(of: root))
        for target in alive(targets) { kill(target.pid, SIGKILL) }
    }
}
