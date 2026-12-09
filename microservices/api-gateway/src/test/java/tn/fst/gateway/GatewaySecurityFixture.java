package tn.fst.gateway;
import java.util.UUID;
import org.springframework.security.crypto.password.Pbkdf2PasswordEncoder;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
abstract class GatewaySecurityFixture {
 static final String USER="test-"+UUID.randomUUID();
 static final String PASSWORD=UUID.randomUUID().toString();
 @DynamicPropertySource static void securityProperties(DynamicPropertyRegistry registry){
  registry.add("gateway.auth.username",()->USER);
  String hash="{pbkdf2@SpringSecurity_v5_8}"+Pbkdf2PasswordEncoder.defaultsForSpringSecurity_v5_8().encode(PASSWORD);
  registry.add("gateway.auth.password-hash",()->hash);
 }
 static String basic(){return "Basic "+java.util.Base64.getEncoder().encodeToString((USER+":"+PASSWORD).getBytes(java.nio.charset.StandardCharsets.UTF_8));}
}
