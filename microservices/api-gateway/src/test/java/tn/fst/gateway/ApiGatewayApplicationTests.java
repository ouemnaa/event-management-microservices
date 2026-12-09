package tn.fst.gateway;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
@SpringBootTest(properties = {"spring.config.name=isolated-test", "spring.config.import=", "spring.cloud.config.enabled=false", "eureka.client.enabled=false"}, webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class ApiGatewayApplicationTests extends GatewaySecurityFixture { @Test void contextLoads() { } }
