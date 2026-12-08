package tn.fst.events.persistence;
import java.util.List;
import org.springframework.data.jpa.repository.JpaRepository;
import tn.fst.events.domain.Registration;
public interface RegistrationRepository extends JpaRepository<Registration,Long> {
 boolean existsByEventIdAndParticipantId(int eventId,int participantId);
 org.springframework.data.domain.Page<Registration> findByEventIdOrderByIdAsc(int eventId,org.springframework.data.domain.Pageable pageable);
 java.util.List<Registration> findByEventId(int eventId);
 long countByEventId(int eventId);
 long deleteByEventIdAndParticipantId(int eventId,int participantId);
}
