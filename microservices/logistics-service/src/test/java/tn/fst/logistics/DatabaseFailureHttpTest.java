package tn.fst.logistics;

import java.net.URI;
import java.net.http.*;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.transaction.CannotCreateTransactionException;
import tn.fst.logistics.repositories.LogisticsRepository;
import static org.mockito.Mockito.when;
import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest(properties = {"spring.config.name=isolated-test", "spring.cloud.config.enabled=false",
    "eureka.client.enabled=false", "spring.datasource.url=jdbc:h2:mem:database-failure;DB_CLOSE_DELAY=-1",
    "spring.datasource.driver-class-name=org.h2.Driver", "spring.datasource.username=sa", "spring.datasource.password="},
    webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class DatabaseFailureHttpTest {
    @LocalServerPort int port;
    @MockitoBean LogisticsRepository repository;

    @Test void transactionConnectionFailureIsAnExplicit503() throws Exception {
        when(repository.findById(1)).thenThrow(new CannotCreateTransactionException("connection unavailable"));
        var response = HttpClient.newHttpClient().send(HttpRequest.newBuilder(
                URI.create("http://localhost:" + port + "/logistics/1")).build(), HttpResponse.BodyHandlers.ofString());
        assertThat(response.statusCode()).isEqualTo(503);
        assertThat(response.body()).contains("DATABASE_UNAVAILABLE").doesNotContain("connection unavailable");
    }
}
