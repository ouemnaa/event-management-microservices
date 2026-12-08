package tn.fst.logistics;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
@SpringBootTest(properties = {"spring.config.name=isolated-test", "spring.config.import=", "spring.cloud.config.enabled=false", "eureka.client.enabled=false",
    "spring.datasource.url=jdbc:h2:mem:logistics;DB_CLOSE_DELAY=-1", "spring.datasource.driver-class-name=org.h2.Driver",
    "spring.datasource.username=sa", "spring.datasource.password=", "spring.jpa.hibernate.ddl-auto=create-drop"},
    webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class LogisticsServiceApplicationTests { @Test void contextLoads() { } }
