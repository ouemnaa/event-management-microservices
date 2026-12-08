package tn.fst.logisticsclient.clients;

import org.springframework.cloud.openfeign.FeignClient;
import org.springframework.context.annotation.Profile;
import org.springframework.web.bind.annotation.GetMapping;
import tn.fst.logisticsclient.dto.LogisticsDTO;

@Profile("demo")
@FeignClient(name = "bad-url", url = "${DEMO_NETWORK_URL:http://127.0.0.1:1}")
public interface BadUrlClient {

    @GetMapping("/logistics/1")
    LogisticsDTO get();
}