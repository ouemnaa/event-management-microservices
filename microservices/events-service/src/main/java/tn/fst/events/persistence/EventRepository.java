package tn.fst.events.persistence;
import java.util.Optional;
import java.time.LocalDate;
import java.util.List;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.*;
import org.springframework.data.repository.query.Param;
import tn.fst.events.domain.Event;
public interface EventRepository extends JpaRepository<Event,Integer> {
 @Lock(LockModeType.PESSIMISTIC_WRITE) @Query("select e from Event e where e.idEvent=:id") Optional<Event> lock(@Param("id") int id);
 List<Event> findAllByOrderByDateDebutAscIdEventAsc();
 List<Event> findByDateDebutBetweenOrderByDateDebutAscIdEventAsc(LocalDate from,LocalDate to);
 List<Event> findByDateDebutGreaterThanEqualOrderByDateDebutAscIdEventAsc(LocalDate date);
}
