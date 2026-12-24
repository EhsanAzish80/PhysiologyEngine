import Foundation
import Darwin

/// These are elapsed clocks, not a process-suspension detector. Absolute time
/// excludes system sleep, but can advance while this process is suspended.
nonisolated struct CatchUpTimeSample:Sendable {
    let wall:Double,active:Double,cpu:Double
    static func read()->Self {
        var info=mach_timebase_info_data_t();mach_timebase_info(&info)
        let scale=Double(info.numer)/Double(info.denom)/1_000_000_000
        var cpu=timespec();clock_gettime(CLOCK_PROCESS_CPUTIME_ID,&cpu)
        return .init(wall:Double(mach_continuous_time())*scale,
                     active:Double(mach_absolute_time())*scale,
                     cpu:Double(cpu.tv_sec)+Double(cpu.tv_nsec)/1_000_000_000)
    }
}
nonisolated final class CatchUpTiming {
    struct Elapsed {
        let wall:Double,active:Double,cpu:Double
        var suspended:Double {max(0,wall-active)}
        var audit:[String:Double] { ["wall":wall,"active":active,"suspended":suspended,"cpu":cpu,"activeOverrun":active>4 ? 1:0] }
    }
    private let read:()->CatchUpTimeSample
    private let start:CatchUpTimeSample
    init(start:CatchUpTimeSample?=nil,read:@escaping ()->CatchUpTimeSample=CatchUpTimeSample.read){self.read=read;self.start=start ?? read()}
    func elapsed()->Elapsed {
        let n=read()
        return .init(wall:max(0,n.wall-start.wall),active:max(0,n.active-start.active),cpu:max(0,n.cpu-start.cpu))
    }
}

/// Idempotent completion used by HealthKit's callback and cancellation races.
nonisolated final class DeliveryCompletion: @unchecked Sendable {
    private let lock=NSLock()
    private var callback:(()->Void)?
    init(_ callback:@escaping ()->Void){self.callback=callback}
    func finish(){lock.lock();let action=callback;callback=nil;lock.unlock();action?()}
}

/// Resolve exactly once whether the query, cancellation or active timeout wins.
nonisolated final class QueryResultGate<Value>: @unchecked Sendable {
    private let lock=NSLock()
    private var continuation:CheckedContinuation<Value,Never>?
    private var result:Value?
    private var finished=false
    func install(_ continuation:CheckedContinuation<Value,Never>) {
        lock.lock()
        if finished {let value=result!;lock.unlock();continuation.resume(returning:value)}
        else {self.continuation=continuation;lock.unlock()}
    }
    func resolve(_ value:Value) {
        lock.lock();guard !finished else{lock.unlock();return}
        finished=true;result=value;let c=continuation;continuation=nil;lock.unlock();c?.resume(returning:value)
    }
}

nonisolated enum HealthDeliverySequence {
    static func run(completion:DeliveryCompletion,operation:@MainActor () async->Void) async {
        defer {completion.finish()}
        await CatchUpExecution.$start.withValue(CatchUpTimeSample.read()){await operation()}
    }
}

nonisolated enum CatchUpExecution {
    @TaskLocal static var start:CatchUpTimeSample?
}
