import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'app_toast.dart';
import 'utils/task_logic.dart';

class DailyTasksList extends StatefulWidget {
  final String? householdId;

  const DailyTasksList({Key? key, this.householdId}) : super(key: key);

  @override
  _DailyTasksListState createState() => _DailyTasksListState();
}

class _DailyTasksListState extends State<DailyTasksList> {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Stream<QuerySnapshot>? _taskStream;
  String? _streamHouseholdId;

  Stream<QuerySnapshot> _tasksFor(String householdId) {
    if (_taskStream == null || _streamHouseholdId != householdId) {
      _streamHouseholdId = householdId;
      _taskStream = _firestore
          .collection('tasks')
          .where('householdId', isEqualTo: householdId)
          .snapshots();
    }
    return _taskStream!;
  }

  void _updateTaskCompletion(
      String taskId, bool isCompleted, int xpReward) async {
    final user = _auth.currentUser;
    if (user == null) return;

    try {
      await _firestore.runTransaction((transaction) async {
        final taskRef = _firestore.collection('tasks').doc(taskId);
        final userRef = _firestore.collection('users').doc(user.uid);

        final userSnap = await transaction.get(userRef);

        transaction.update(taskRef, {
          'completed': isCompleted,
          'completedBy': isCompleted ? user.uid : FieldValue.delete(),
        });

        if (userSnap.exists) {
          final userData = userSnap.data();

          int currentXp = 0;
          if (userData is Map<String, dynamic> &&
              userData.containsKey('totalXp')) {
            currentXp = parseXp(userData['totalXp'], fallback: 0);
          }

          if (isCompleted) {
            currentXp += xpReward;
          } else {
            currentXp -= xpReward;
            if (currentXp < 0) currentXp = 0;
          }

          int newLevel = (currentXp / 1000).floor() + 1;

          transaction.update(userRef, {
            'totalXp': currentXp,
            'level': newLevel,
          });
        }
      });
    } catch (e) {
      if (mounted) AppToast.error(context, 'Failed to update task');
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _auth.currentUser;

    final targetHouseholdId =
        (widget.householdId == null || widget.householdId!.isEmpty)
            ? user?.uid
            : widget.householdId;

    if (user == null || targetHouseholdId == null) {
      return const Center(child: Text('Please log in'));
    }

    return StreamBuilder<QuerySnapshot>(
      stream: _tasksFor(targetHouseholdId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        } else if (snapshot.hasError) {
          return Center(child: Text('Error loading tasks: ${snapshot.error}'));
        } else {
          final docs = snapshot.data?.docs ?? [];
          final tasks = docs.map((d) {
            final data = d.data() as Map<String, dynamic>;
            data['id'] = d.id;
            return data;
          }).toList();

          final now = DateTime.now();

          // A dátum lehet Timestamp vagy (régi chat-feladatoknál) szöveg is;
          // a hibás dátumú feladatokat kihagyjuk ahelyett, hogy összeomlana a lista.
          final todaysTasks = tasks.where((task) {
            final taskDate = parseTaskDate(task['date']);
            if (taskDate == null) return false;
            task['_parsedDate'] = taskDate;
            return isSameDay(taskDate, now);
          }).toList()
            ..sort((a, b) => (a['_parsedDate'] as DateTime)
                .compareTo(b['_parsedDate'] as DateTime));
          final openTasks =
              todaysTasks.where((task) => task['completed'] != true).toList();

          int completedCount =
              todaysTasks.where((task) => task['completed'] == true).length;
          int totalTasks = todaysTasks.length;

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: LinearProgressIndicator(
                        value: totalTasks > 0 ? completedCount / totalTasks : 0,
                        backgroundColor: Colors.grey[300],
                        valueColor:
                            const AlwaysStoppedAnimation<Color>(Colors.green),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text('$completedCount/$totalTasks completed',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              Expanded(
                child: openTasks.isEmpty
                    ? Center(
                        child: Text(todaysTasks.isEmpty
                            ? 'No tasks for today'
                            : 'All tasks done for today! 🎉'))
                    : ListView.builder(
                        itemCount: openTasks.length,
                        itemBuilder: (context, index) {
                          final task = openTasks[index];
                          final date = task['_parsedDate'] as DateTime;
                          final formattedDate =
                              '${date.month}-${date.day} ${date.hour}:${date.minute.toString().padLeft(2, '0')}';

                          final int xpReward = parseXp(task['xpReward']);

                          return Card(
                            margin: const EdgeInsets.symmetric(vertical: 8),
                            child: Padding(
                              padding: const EdgeInsets.all(12.0),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(formattedDate),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        task['petName'] ?? 'No Pet Name',
                                        style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold),
                                      ),
                                      Text(
                                        task['description'] ?? 'No Description',
                                      ),
                                      Text(
                                        '+$xpReward XP',
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: Colors.amber[700],
                                            fontWeight: FontWeight.bold),
                                      ),
                                    ],
                                  ),
                                  ),
                                  Checkbox(
                                    value: task['completed'] ?? false,
                                    onChanged: (value) {
                                      if (value != null) {
                                        _updateTaskCompletion(
                                            task['id'], value, xpReward);
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        }
      },
    );
  }
}
