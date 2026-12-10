package tn.fst.logistics;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.MethodSource;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.logistics.entities.Logistics;
import tn.fst.logistics.repositories.LogisticsRepository;
import tn.fst.logistics.services.LogisticsServiceImpl;
import java.util.Optional;
import java.util.stream.Stream;
import static org.assertj.core.api.Assertions.*;
import static org.mockito.Mockito.*;

class LogisticsValidationTest {
 static Stream<Logistics> invalidResources(){
  return Stream.of(resource(null,1,1),resource(" ",1,1),resource("Chair",Float.NaN,1),
   resource("Chair",Float.POSITIVE_INFINITY,1),resource("Chair",-1,1),resource("Chair",1,-1));
 }
 static Logistics resource(String description,float price,int quantity){
  var value=new Logistics();value.setDescription(description);value.setPrixUnit(price);value.setQuantite(quantity);return value;
 }
 @ParameterizedTest @MethodSource("invalidResources")
 void invalidValuesNeverReachPersistence(Logistics value){
  var repository=mock(LogisticsRepository.class);var service=new LogisticsServiceImpl(repository);
  assertThatThrownBy(()->service.addLogistics(value)).isInstanceOf(ResponseStatusException.class).hasMessageContaining("400");
  verifyNoInteractions(repository);
 }
 @Test void missingUpdateIdentityNeverReachesPersistence(){
  var repository=mock(LogisticsRepository.class);var service=new LogisticsServiceImpl(repository);
  var value=resource("Chair",1,1);
  assertThatThrownBy(()->service.updateLogistics(value)).isInstanceOf(ResponseStatusException.class).hasMessageContaining("400");
  verifyNoInteractions(repository);
 }
 @Test void archiveAlsoClearsReservationAndHidesResource(){
  var repository=mock(LogisticsRepository.class);var service=new LogisticsServiceImpl(repository);
  var value=resource("Chair",2.5f,4);value.setIdLog(9);value.setReserve(true);
  when(repository.findById(9)).thenReturn(Optional.of(value));service.deleteLogistics(9);
  assertThat(value.isArchived()).isTrue();assertThat(value.isReserve()).isFalse();verify(repository).save(value);
  assertThatThrownBy(()->service.getLogisticsById(9)).isInstanceOf(ResponseStatusException.class).hasMessageContaining("404");
 }
 @Test void zeroPriceAndQuantityRemainSupportedByBackendRules(){
  var repository=mock(LogisticsRepository.class);var service=new LogisticsServiceImpl(repository);
  var value=resource("Available",0,0);value.setArchived(true);when(repository.save(value)).thenReturn(value);
  assertThat(service.addLogistics(value)).isSameAs(value);assertThat(value.isArchived()).isFalse();
 }
}
