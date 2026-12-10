package tn.fst.logisticsclient.controllers;

import java.util.Map;
import lombok.RequiredArgsConstructor;
import org.springframework.context.annotation.Profile;
import org.springframework.web.bind.annotation.*;
import tn.fst.logisticsclient.clients.*;
import tn.fst.logisticsclient.services.*;
import tn.fst.logisticsclient.dto.LogisticsDTO;

@Profile("demo")
@RestController
@RequestMapping("/client")
@RequiredArgsConstructor
public class DemoController {
    private final LogisticsFeignClient client;
    private final BadUrlClient badClient;
    private final ResilientCalls calls;
    @GetMapping("/faults/slow")
    public LogisticsDTO slow() { return calls.execute(() -> LogisticsResilientService.validate(client.slow())); }
    @GetMapping("/faults/corrupted")
    public LogisticsDTO corrupted() { return calls.execute(() -> LogisticsResilientService.validate(client.corrupted())); }
    @GetMapping("/faults/bad-url")
    public LogisticsDTO network() { return calls.execute(() -> LogisticsResilientService.validate(badClient.get())); }
    @GetMapping("/demo/state")
    public Map<String, Object> state() {
        return Map.of("state", calls.breaker().getState().name(), "attempts", calls.attempts(),
            "transitions", calls.transitions(), "bufferedCalls", calls.breaker().getMetrics().getNumberOfBufferedCalls(),"attemptTimeline",calls.timeline());
    }
}
