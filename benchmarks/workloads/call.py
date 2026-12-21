def square(n): return n*n
tally = 0
for i in range(1, 50001):
    tally += square(i)
print(tally)
