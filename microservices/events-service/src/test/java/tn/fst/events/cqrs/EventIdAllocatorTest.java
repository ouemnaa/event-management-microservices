package tn.fst.events.cqrs;

import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.JdbcTemplate;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;
import static org.assertj.core.api.Assertions.*;

class EventIdAllocatorTest {
 @Test void missingAllocatorDoesNotWriteOrAllocateAnIdentity(){
  var jdbc=mock(JdbcTemplate.class);when(jdbc.queryForObject(anyString(),eq(Long.class))).thenReturn(null,0L);
  var allocator=new EventIdAllocator(jdbc);
  assertThatThrownBy(allocator::next).isInstanceOf(IllegalStateException.class).hasMessageContaining("unavailable");
  verify(jdbc,never()).update(anyString(),any(Object[].class));
 }
 @Test void missingMaximumFailsWithoutNullUnboxing(){
  var jdbc=mock(JdbcTemplate.class);when(jdbc.queryForObject(anyString(),eq(Long.class))).thenReturn(1L,null);
  var allocator=new EventIdAllocator(jdbc);
  assertThatThrownBy(allocator::next).isInstanceOf(IllegalStateException.class);
 }
 @Test void corruptNegativeStateIsRejected(){
  var jdbc=mock(JdbcTemplate.class);when(jdbc.queryForObject(anyString(),eq(Long.class))).thenReturn(-1L,0L);
  var allocator=new EventIdAllocator(jdbc);
  assertThatThrownBy(allocator::next).isInstanceOf(IllegalStateException.class);
 }
 @Test void capacityCheckPreventsOverflowAndWrites(){
  var jdbc=mock(JdbcTemplate.class);when(jdbc.queryForObject(anyString(),eq(Long.class))).thenReturn(1L,Long.MAX_VALUE);
  var allocator=new EventIdAllocator(jdbc);
  assertThatThrownBy(allocator::next).isInstanceOf(IllegalStateException.class).hasMessageContaining("capacity");
  verify(jdbc,never()).update(anyString(),any(Object[].class));
 }
 @Test void nextIdentityFollowsLargestPersistedEvent(){
  var jdbc=mock(JdbcTemplate.class);when(jdbc.queryForObject(anyString(),eq(Long.class))).thenReturn(3L,50L);
  assertThat(new EventIdAllocator(jdbc).next()).isEqualTo(51);
  verify(jdbc).update("UPDATE event_id_allocator SET next_id=? WHERE slot=1",52L);
 }
}
