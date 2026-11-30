package top.productivitytools.habits.api.repositories;

import java.util.List;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

import top.productivitytools.habits.api.entities.Habit;

public interface HabitRepo extends JpaRepository<Habit, Integer> {

    List<Habit> findAllByOrderBySortOrderAscIdAsc();

    @Query("select coalesce(max(h.sortOrder), 0) from Habit h")
    int findMaxSortOrder();
}
